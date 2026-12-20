import AppKit
import AVFoundation
import DriftCore
import Observation
import SwiftUI

/// State and actions for the settings window. Edits go to an `EditorSession` draft and the
/// preview; the desktop only changes on Apply.
@Observable
@MainActor
final class SettingsModel {
    enum PreviewVisibility { case visible, occluded, closed }

    struct Banner: Equatable {
        enum Style { case error, warning }
        let style: Style
        let title: String
        let message: String?
    }

    @ObservationIgnored let coordinator: AppCoordinator
    let loginItems: LoginItemController

    let updates = UpdateCenter()
    var about = false
    var libraryVisible = false
    var selectedAlbum: UUID?
    var transfer: Transfer?
    var libraryMessage = ""
    var transferring = false
    var albums: [Album] = UserDefaults.standard.data(forKey: "albums.v1").flatMap { try? JSONDecoder().decode([Album].self, from: $0) } ?? [] {
        didSet { if let data = try? JSONEncoder().encode(albums) { UserDefaults.standard.set(data, forKey: "albums.v1") } }
    }
    var accent = defaultTint
    var saving = false
    @ObservationIgnored private var remaining: TimeInterval?
    @ObservationIgnored private var deadline: TimeInterval?
    @ObservationIgnored private var sharing = false
    var clips: [Clip] = UserDefaults.standard.data(forKey:"clips").flatMap { try? JSONDecoder().decode([Clip].self,from:$0) } ?? [] {
        didSet { scheduleRotation(); if let data = try? JSONEncoder().encode(clips) { UserDefaults.standard.set(data,forKey:"clips") } }
    }
    @ObservationIgnored private var previewTask: Task<Void,Never>?
    @ObservationIgnored private var debounce: Task<Void,Never>?
    @ObservationIgnored private var rotationTimer: Timer?
    var session = EditorSession() { didSet { scheduleRotation() } }
    private(set) var draftInfo: VideoInfo?
    private(set) var isValidating = false { didSet { scheduleRotation() } }
    var isApplying = false { didSet { scheduleRotation() } }
    private(set) var isPaused = false
    private(set) var previewPlayer: AVPlayer?
    private(set) var isPreviewLoading = false
    private(set) var displayAspectRatio: CGFloat = 16.0 / 10.0
    var banner: Banner?

    @ObservationIgnored private var previewEngine: LoopingPlayer?
    @ObservationIgnored private var previewVisibility: PreviewVisibility = .closed
    @ObservationIgnored private var validationToken = UUID()
    @ObservationIgnored private var screenObserver: NSObjectProtocol?

    init(coordinator: AppCoordinator, loginItems: LoginItemController) {
        self.coordinator = coordinator
        self.loginItems = loginItems
        coordinator.wallpaper.onPlaybackChange = { [weak self] in
            self?.scheduleRotation()
            self?.reconcilePreview()
        }
        coordinator.wallpaper.onPolicyChange = { [weak self] in
            guard let self, self.previewVisibility == .visible, !self.sharing else { return }
            self.reloadPreview()
        }
        coordinator.wallpaper.onPowerChange = { [weak self] in
            guard let self else { return }
            self.saving = self.coordinator.wallpaper.saving
        }
        coordinator.addListener { [weak self] in self?.syncFromCoordinator() }
        updateDisplayAspectRatio()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateDisplayAspectRatio() }
        }
    }

    // MARK: Draft settings (bound to controls)

    var speed: Double {
        get { session.draftSettings.speed }
        set {
            session.draftSettings.speed = newValue
            debounce?.cancel()
            debounce = Task {
                try? await Task.sleep(for: .milliseconds(200))
                if !Task.isCancelled { reloadPreview() }
            }
        }
    }

    var brightness: Double {
        get { session.draftSettings.brightness }
        set { session.draftSettings.brightness = newValue }
    }

    var scaling: VideoScaling {
        get { session.draftSettings.scaling }
        set { session.draftSettings.scaling = newValue }
    }

    var draftSettings: WallpaperSettings { session.draftSettings }
    var hasDraft: Bool { session.draftMedia != nil }
    var canApply: Bool { session.canApply && !isApplying && !isValidating }
    var canReset: Bool { session.canReset && !isApplying }
    var isLive: Bool { session.isLive }

    var draftFileName: String {
        draftInfo?.fileName ?? session.draftMedia?.lastPathComponent ?? ""
    }

    enum Status { case notApplied, live, paused, unapplied, saving }

    var status: Status {
        if session.hasUnappliedChanges { return session.isLive ? .unapplied : .notApplied }
        if saving && session.isLive && !isPaused { return .saving }
        if session.isLive { return isPaused ? .paused : .live }
        return .notApplied
    }

    // MARK: Choosing media

    func chooseVideo() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Video"
        panel.prompt = "Choose"
        panel.message = "Choose an MP4 or MOV file to use as your wallpaper."
        panel.allowedContentTypes = VideoValidator.supportedContentTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = session.draftMedia?.deletingLastPathComponent()
            ?? FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
        NSApp.activate()
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { self?.load(url) }
        }
    }

    /// Accepts the first file from a drop. Returns false if nothing usable was dropped.
    @discardableResult
    func handleDrop(_ urls: [URL]) -> Bool {
        guard let url = urls.first else { return false }
        if urls.count > 1 {
            libraryVisible = true
            addFiles(urls, to: nil)
        } else if ["driftpack", "driftwall", "driftrecipe"].contains(url.pathExtension.lowercased()) {
            about = false
            libraryVisible = true
            addFiles([url], to: nil)
        } else { load(url) }
        return true
    }

    /// Validates asynchronously; only a playable video replaces the current draft.
    func load(_ url: URL, replacing old: URL? = nil) {
        let token = UUID()
        validationToken = token
        isValidating = true
        Task {
            do {
                let info = try await VideoValidator.validate(url)
                guard token == validationToken else { return }
                isValidating = false
                if let old, let i = clips.firstIndex(where: { $0.url == old }) {
                    guard !clips.contains(where: { $0.url == url && $0.url != old }) else {
                        banner = Banner(style: .error, title: "Already in your library", message: "Choose a different file to relink.")
                        return
                    }
                    for j in albums.indices where albums[j].cover == old { albums[j].cover = url }
                    clips[i].url = url
                }
                draftInfo = info
                let changed = session.draftMedia.map { !EditorSession.sameFile($0, url) } ?? true
                session.selectMedia(url)
                if changed {
                    session.draftSettings = clips.first(where:{$0.url == url})?.settings ?? .default
                    remember(url,draftSettings,overwrite:false)
                    artwork(url)
                }
                banner = nil
                if changed { reloadPreview() }
            } catch {
                guard token == validationToken else { return }
                isValidating = false
                show(error)
            }
        }
    }

    // MARK: Actions

    func apply() {
        guard canApply, let url = session.draftMedia else { return }
        let settings = session.draftSettings
        isApplying = true
        Task {
            defer { isApplying = false }
            do {
                // Re-check right before applying: the file may have changed since it was chosen.
                _ = try await VideoValidator.validate(url)
                try await coordinator.apply(url: url, settings: settings)
                banner = nil
            } catch is CancellationError {
                return
            } catch {
                show(error, title: "Couldn't apply wallpaper")
            }
        }
    }

    func resetAdjustments() {
        session.resetAdjustments()
        reloadPreview()
        previewEngine?.speed = session.draftSettings.speed
    }

    func revertToApplied() {
        let previous = session.draftMedia
        session.revertToApplied()
        previewEngine?.speed = session.draftSettings.speed
        reloadPreview()
        if previous != session.draftMedia {
            refreshDraftInfo()
        }
    }

    func togglePause() { coordinator.togglePause() }
    func removeWallpaper() { coordinator.remove() }

    func dismissBanner() {
        banner = nil
        coordinator.clearIssue()
    }

    // MARK: Preview lifecycle

    /// Called by the window controller. Closed or minimized releases the decoder entirely;
    /// fully covered pauses it.
    func setPreviewVisibility(_ visibility: PreviewVisibility) {
        let old = previewVisibility
        previewVisibility = visibility
        switch visibility {
        case .closed, .occluded:
            debounce?.cancel()
            tearDownPreview()
        case .visible:
            if old == .visible, previewEngine != nil || sharing { return }
            loginItems.refresh()
            updateDisplayAspectRatio()
            if previewEngine == nil { reloadPreview() } else { previewEngine?.play() }
        }
    }

    func adjust(_ d: Dial, _ value: Double) {
        let old = draftSettings.studio.renderKey
        session.draftSettings.studio[d] = value
        guard draftSettings.studio.renderKey != old else { return }
        debounce?.cancel()
        debounce = Task {
            try? await Task.sleep(for:.milliseconds(300))
            if !Task.isCancelled { reloadPreview() }
        }
    }

    // Only layer properties (zoom, fit, dimming and particles) can differ
    // while sharing the decoder. Never change playback on a borrowed player.
    private func reconcilePreview() {
        guard previewVisibility == .visible, let url = session.draftMedia else { return }
        if let shared = coordinator.wallpaper.sharedPlayer(for: url, settings: draftSettings) {
            guard previewPlayer !== shared else { return }
            tearDownPreview()
            sharing = true
            previewPlayer = shared
        } else if sharing {
            reloadPreview()
        }
    }

    func scheduleRotation(reset: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        if reset {
            rotationTimer?.invalidate()
            rotationTimer = nil
            deadline = nil
            remaining = nil
        }
        let seconds = UserDefaults.standard.integer(forKey: "rotation")
        guard seconds > 0, coordinator.wallpaper.canRotate, let current = coordinator.applied,
              !isApplying, !isValidating, !session.hasUnappliedChanges,
              clips.contains(where: { $0.queued && $0.url != current.url }) else {
            if let deadline { remaining = max(0.1, deadline - now) }
            rotationTimer?.invalidate()
            rotationTimer = nil
            deadline = nil
            return
        }
        guard rotationTimer == nil else { return }
        let interval = remaining ?? Double(seconds)
        remaining = nil
        deadline = now + interval
        rotationTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.rotationTimer = nil
                self.deadline = nil
                self.rotationTick()
                self.scheduleRotation()
            }
        }
        rotationTimer?.tolerance = min(1, interval * 0.05)
    }

    func reloadPreview() {
        debounce?.cancel()
        tearDownPreview()
        guard previewVisibility == .visible, let url = session.draftMedia else { return }
        reconcilePreview()
        guard !sharing else { return }
        let engine = LoopingPlayer()
        engine.speed = session.draftSettings.speed
        previewEngine = engine
        isPreviewLoading = true
        let studio = draftSettings.studio
        previewTask = Task {
            do {
                try await engine.load(url:url,studio:studio)
                guard previewEngine === engine else { return }
                isPreviewLoading = false
                previewPlayer = engine.player
                attachPreviewFailureHandler(to: engine)
                if previewVisibility == .visible { engine.play() }
            } catch is CancellationError {
                return
            } catch {
                guard previewEngine === engine else { return }
                isPreviewLoading = false
                show(error, title: "Couldn't preview video")
            }
        }
    }

    private func attachPreviewFailureHandler(to engine: LoopingPlayer) {
        engine.onFailure = { [weak self] error in self?.show(error) }
    }

    private func tearDownPreview() {
        sharing = false
        previewTask?.cancel()
        previewTask = nil
        previewEngine?.stop()
        previewEngine = nil
        previewPlayer = nil
        isPreviewLoading = false
    }

    // MARK: Sync

    private func syncFromCoordinator() {
        let previousDraft = session.draftMedia
        if let applied = coordinator.applied {
            if applied.url != session.appliedMedia || applied.settings != session.appliedSettings {
                remember(applied.url,applied.settings)
            }
            if applied.url != session.appliedMedia {
                if let i = clips.firstIndex(where: { $0.url == applied.url }) { clips[i].lastUsed = Date() }
                scheduleRotation(reset: true)
            }
        }
        if session.draftMedia == nil, coordinator.applied == nil, let saved = coordinator.savedSettings {
            session.draftSettings = saved
        }
        session.markApplied(media: coordinator.applied?.url, settings: coordinator.applied?.settings)
        isPaused = coordinator.isPaused
        if let issue = coordinator.issue {
            show(issue)
        }
        reconcilePreview()
        if previousDraft != session.draftMedia {
            refreshDraftInfo()
            reloadPreview()
        }
    }

    private func refreshDraftInfo() {
        guard let url = session.draftMedia else {
            draftInfo = nil
            return
        }
        artwork(url)
        Task {
            let info = try? await VideoValidator.validate(url)
            if session.draftMedia == url { draftInfo = info }
        }
    }

    private func show(_ error: Error, title: String? = nil) {
        if let media = error as? MediaError {
            banner = Banner(style: .error, title: title ?? media.errorDescription ?? "Something went wrong",
                            message: title == nil ? media.recoverySuggestion : media.fullMessage)
        } else {
            banner = Banner(style: .error, title: title ?? "Something went wrong",
                            message: error.localizedDescription)
        }
    }

    private func updateDisplayAspectRatio() {
        guard let frame = NSScreen.screens.first?.frame, frame.height > 0 else { return }
        displayAspectRatio = frame.width / frame.height
    }
}
