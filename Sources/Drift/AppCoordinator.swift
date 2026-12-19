import AppKit
import DriftCore

/// Connects the wallpaper (playback + window) with persistence. The settings UI and menu bar
/// talk only to this type.
@MainActor
final class AppCoordinator {
    struct Applied: Equatable {
        let url: URL
        let settings: WallpaperSettings
    }

    let store: ConfigurationStore
    let wallpaper: WallpaperController

    private(set) var applied: Applied?
    private(set) var isPaused = false
    /// Why the saved wallpaper couldn't be shown (missing file, playback failure…).
    private(set) var issue: MediaError?

    private var listeners: [() -> Void] = []

    init(store: ConfigurationStore, wallpaper: WallpaperController) {
        self.store = store
        self.wallpaper = wallpaper
        wallpaper.onFailure = { [weak self] error in
            guard let self else { return }
            self.applied = nil
            self.issue = error
            self.notify()
        }
    }

    func addListener(_ listener: @escaping () -> Void) {
        listeners.append(listener)
    }

    private func notify() {
        listeners.forEach { $0() }
    }

    var hasSavedWallpaper: Bool { applied != nil || store.hasSavedWallpaper }

    /// Settings saved for a wallpaper that can't currently be shown, so the editor can keep them.
    var savedSettings: WallpaperSettings? { store.load()?.settings }

    // MARK: Lifecycle

    /// Restores the wallpaper saved by a previous launch. Returns false if there was nothing
    /// to restore or it failed (see `issue`).
    @discardableResult
    func restore() async -> Bool {
        guard let stored = store.load() else { return false }
        switch ConfigurationStore.resolve(stored) {
        case .failure(let error):
            issue = error
            notify()
            return false
        case .success(let resolved):
            var record = stored
            if let fresh = resolved.refreshedBookmark {
                record.bookmark = fresh
                record.path = resolved.url.path
                try? store.save(record)
            }
            do {
                _ = try await VideoValidator.validate(resolved.url)
                isPaused = record.isPaused
                wallpaper.isUserPaused = record.isPaused
                try await wallpaper.show(url: resolved.url, settings: record.settings)
                applied = Applied(url: resolved.url, settings: record.settings)
                issue = nil
                notify()
                return true
            } catch {
                issue = error as? MediaError ?? .notPlayable(fileName: resolved.url.lastPathComponent)
                notify()
                return false
            }
        }
    }

    /// Applies a validated video and settings to the desktop, then persists them. On failure
    /// the previous wallpaper and saved configuration are left as they were.
    func apply(url: URL, settings: WallpaperSettings) async throws {
        // Create the bookmark first: if access can't be saved, nothing changes.
        let record = try ConfigurationStore.makeStoredWallpaper(url: url, settings: settings, isPaused: isPaused)
        try await wallpaper.show(url: url, settings: settings)
        try? store.save(record)
        applied = Applied(url: url, settings: settings)
        issue = nil
        notify()
    }

    func setPaused(_ paused: Bool) {
        guard applied != nil else { return }
        isPaused = paused
        wallpaper.isUserPaused = paused
        store.setPaused(paused)
        notify()
    }

    func togglePause() {
        setPaused(!isPaused)
    }

    /// Removes the live wallpaper and forgets the saved one, revealing the system wallpaper.
    func remove() {
        wallpaper.remove()
        store.clear()
        applied = nil
        isPaused = false
        wallpaper.isUserPaused = false
        issue = nil
        notify()
    }

    func clearIssue() {
        guard issue != nil else { return }
        issue = nil
        notify()
    }

    func prepareForTermination() {
        wallpaper.remove()
    }
}
