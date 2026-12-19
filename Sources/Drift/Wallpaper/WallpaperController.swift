import AppKit
import AVFoundation
import DriftCore
import IOKit.ps

/// Owns the desktop wallpaper window and its player. Keeps the wallpaper on the main display
/// through display changes, pauses for sleep / lock / full occlusion, and swaps videos only
/// after the new one is proven playable so a failure leaves the previous wallpaper intact.
@MainActor
final class WallpaperController {
    private var mirrors = [WallpaperWindow]()
    private var powerSource: CFRunLoopSource?
    var onPlaybackChange: (() -> Void)?
    private var running = false
    private var limit = DisplayPolicy.current
    private var hiddenTask: Task<Void, Never>?
    private var unloaded = false
    private var policyTask: Task<Void, Never>?
    var onPolicyChange: (() -> Void)?

    func sharedPlayer(for url: URL, settings draft: WallpaperSettings) -> AVPlayer? {
        guard self.url == url, let engine, engine.isPlaying,
              PlaybackBudget.canShare(draft, settings) else { return nil }
        return engine.player
    }

    deinit {
        if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
        for (center, token) in observers { center.removeObserver(token) }
    }
    private(set) var saving = false {
        didSet { if saving != oldValue { onPowerChange?() } }
    }
    var onPowerChange: (() -> Void)?
    private var revision = UUID()
    private var window: WallpaperWindow?
    private let surface = VideoSurfaceView()
    private var engine: LoopingPlayer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []


    private(set) var url: URL?
    private(set) var settings = WallpaperSettings.default

    /// Explicit Pause from the user (persisted by the coordinator).
    var isUserPaused = false {
        didSet { updatePlayback() }
    }

    // Automatic, non-persisted reasons to suspend decoding.
    private var systemAsleep = false
    private var screensAsleep = false
    private var sessionInactive = false
    private var isOccluded = false

    /// Reported when a running wallpaper can no longer play; the window is already removed.
    var onFailure: ((MediaError) -> Void)?

    var isActive: Bool { engine != nil }

    init() {
        observeSystem()
    }

    // MARK: Public API

    /// Shows `url` with `settings`. Settings-only changes are applied in place. For a new file,
    /// the replacement is fully loaded first; if that throws, the current wallpaper is untouched.
    func show(url: URL, settings: WallpaperSettings) async throws {
        let id = UUID()
        revision = id
        if self.settings.studio.renderKey == settings.studio.renderKey, let engine, engine.limit == DisplayPolicy.current, engine.speed == settings.speed, engine.isHealthy, let current = self.url, EditorSession.sameFile(current, url) {
            update(settings: settings)
            return
        }

        let candidate = LoopingPlayer()
        candidate.speed = settings.speed
        try await candidate.load(url:url,studio:settings.studio)
        guard id == revision else { candidate.stop(); throw CancellationError() }

        let previous = engine
        unloaded = false
        hiddenTask?.cancel()
        hiddenTask = nil
        engine = candidate
        self.url = url
        candidate.onFailure = { [weak self, weak candidate] error in
            guard let self, let candidate, self.engine === candidate else { return }
            self.remove()
            self.onFailure?(error)
        }
        surface.player = candidate.player
        update(settings: settings)
        installWindowIfNeeded()
        syncDisplays()
        checkPower()
        updatePlayback()
        previous?.stop()
        onPlaybackChange?()
    }

    func update(settings: WallpaperSettings) {
        self.settings = settings
        surface.apply(settings)
        for mirror in mirrors { (mirror.contentView as? VideoSurfaceView)?.apply(settings) }
        engine?.speed = settings.speed
    }

    /// Tears everything down, revealing the untouched system wallpaper.
    func remove() {
        revision = UUID()
        clearMirrors()
        hiddenTask?.cancel()
        hiddenTask = nil
        unloaded = false
        engine?.stop()
        engine = nil
        url = nil
        surface.player = nil
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
        window = nil
        isOccluded = false
        running = false
        onPlaybackChange?()
    }

    // MARK: Window

    private var targetScreen: NSScreen? {
        // The first screen is the one with the menu bar (the "main display" in System Settings).
        NSScreen.screens.first
    }

    private func installWindowIfNeeded() {
        guard let screen = targetScreen else { return }
        if window == nil {
            let window = WallpaperWindow(frame: screen.frame)
            surface.frame = NSRect(origin: .zero, size: screen.frame.size)
            surface.autoresizingMask = [.width, .height]
            window.contentView = surface
            self.window = window
        }
        window?.setFrame(screen.frame, display: true)
        window?.showOnDesktop()
    }

    private func clearMirrors() {
        for w in mirrors {
            w.orderOut(nil)
            w.contentView = nil
            w.close()
        }
        mirrors.removeAll()
    }

    func syncDisplays() {
        clearMirrors()
        if UserDefaults.standard.bool(forKey:"allDisplays"), let engine {
            for screen in NSScreen.screens.dropFirst() {
                let w = WallpaperWindow(frame:screen.frame)
                let v = VideoSurfaceView(frame:NSRect(origin:.zero,size:screen.frame.size))
                v.autoresizingMask = [.width,.height]
                v.player = engine.player
                v.apply(settings)
                w.contentView = v
                mirrors.append(w)
                w.showOnDesktop()
            }
        }
        checkPower()
        occlusionChanged()
    }

    func checkPower() {
        let next = DisplayPolicy.current
        let changed = next != limit
        limit = next
        saving = UserDefaults.standard.bool(forKey: "saveBattery") && DisplayPolicy.battery
        updatePlayback()
        NotificationCenter.default.post(name: DisplayPolicy.changed, object: nil)
        if changed {
            onPolicyChange?()
        }
        refreshLimitIfNeeded()
    }

    private func refreshLimitIfNeeded() {
        guard let engine, unloaded || engine.limit != limit, let url, shouldPlay, policyTask == nil else { return }
        let token = revision
        policyTask = Task { [weak self] in
            guard let self else { return }
            let requested = self.limit
            defer {
                self.policyTask = nil
                if requested != self.limit { self.refreshLimitIfNeeded() }
            }
            guard token == self.revision, self.shouldPlay else { return }
            do {
                try await self.show(url: url, settings: self.settings)
            } catch {
                if self.unloaded, self.engine === engine {
                    self.remove()
                    self.onFailure?(.playbackFailed(fileName: url.lastPathComponent, reason: error.localizedDescription))
                    return
                }
                // Keep the last playable wallpaper if reconfiguration fails.
                NSLog("Drift display change failed: %@", error.localizedDescription)
            }
        }
    }

    var canRotate: Bool { shouldPlay && engine != nil }

    private func screenParametersChanged() {
        guard engine != nil else { return }
        guard let screen = targetScreen else {
            window?.orderOut(nil)
            return
        }
        if window?.frame != screen.frame || window?.isVisible == false {
            window?.setFrame(screen.frame, display: true)
            window?.showOnDesktop()
        }
        if window == nil { installWindowIfNeeded() }
    }

    private func occlusionChanged() {
        guard let window else { return }
        isOccluded = !window.occlusionState.contains(.visible) && !mirrors.contains { $0.occlusionState.contains(.visible) }
        updatePlayback()
    }

    // MARK: Playback state

    private var shouldPlay: Bool {
        !saving && !isUserPaused && !systemAsleep && !screensAsleep && !sessionInactive && !(isOccluded && DisplayPolicy.enabled("pauseCovered"))
    }

    private func scheduleUnload() {
        guard isOccluded, !isUserPaused, !saving, !unloaded, DisplayPolicy.enabled("pauseCovered"),
              DisplayPolicy.enabled("releaseHidden") else {
            hiddenTask?.cancel()
            hiddenTask = nil
            return
        }
        guard hiddenTask == nil else { return }
        hiddenTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            guard let self else { return }
            self.hiddenTask = nil
            guard self.isOccluded, let engine = self.engine, !engine.isPlaying else { return }
            self.unloaded = true
            engine.stop()
        }
    }

    private func updatePlayback() {
        guard let engine else { return }
        scheduleUnload()
        if shouldPlay {
            if !engine.isPlaying { engine.play() }
            refreshLimitIfNeeded()
        } else if engine.isPlaying {
            engine.pause()
        }
        if running != engine.isPlaying {
            running = engine.isPlaying
            onPlaybackChange?()
        }
    }

    /// After wake the decoder can be invalidated; reload the same file if so.
    private func recoverAfterWake() {
        guard !unloaded, let engine, let url, !engine.isHealthy else {
            updatePlayback()
            return
        }
        let settings = self.settings
        Task { [weak self] in
            guard let self else { return }
            do {
                self.engine = nil  // force a full reload in show()
                try await self.show(url: url, settings: settings)
                engine.stop()
            } catch {
                engine.stop()
                self.remove()
                self.onFailure?(error as? MediaError ?? .playbackFailed(fileName: url.lastPathComponent, reason: nil))
            }
        }
    }

    // MARK: System notifications

    private func observeSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        let app = NotificationCenter.default

        func on(_ center: NotificationCenter, _ name: Notification.Name, _ handler: @escaping @MainActor (WallpaperController) -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    handler(self)
                }
            }
            observers.append((center, token))
        }

        on(app, NSApplication.didChangeScreenParametersNotification) { $0.screenParametersChanged(); $0.syncDisplays() }
        on(app, NSWindow.didChangeOcclusionStateNotification) { $0.occlusionChanged() }
        // IOKit calls back on the main run loop when AC/battery status changes.
        on(app, Notification.Name("DriftPowerSourceChanged")) { $0.checkPower() }
        on(app, .NSProcessInfoPowerStateDidChange) { $0.checkPower() }
        powerSource = IOPSNotificationCreateRunLoopSource({ _ in
            NotificationCenter.default.post(name: Notification.Name("DriftPowerSourceChanged"), object: nil)
        }, nil)?.takeRetainedValue()
        if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }

        on(workspace, NSWorkspace.activeSpaceDidChangeNotification) { $0.screenParametersChanged(); $0.occlusionChanged() }

        on(workspace, NSWorkspace.willSleepNotification) { $0.systemAsleep = true; $0.updatePlayback() }
        on(workspace, NSWorkspace.didWakeNotification) {
            $0.systemAsleep = false
            $0.checkPower()
            $0.screenParametersChanged()
            $0.recoverAfterWake()
        }
        on(workspace, NSWorkspace.screensDidSleepNotification) { $0.screensAsleep = true; $0.updatePlayback() }
        on(workspace, NSWorkspace.screensDidWakeNotification) {
            $0.screensAsleep = false
            $0.recoverAfterWake()
        }
        on(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.sessionInactive = true; $0.updatePlayback() }
        on(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.sessionInactive = false; $0.updatePlayback() }
    }
}
