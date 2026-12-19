import Foundation

/// The applied wallpaper as persisted between launches.
public struct StoredWallpaper: Codable, Equatable, Sendable {
    public static let currentSchema = 1

    /// Bookmark data so the file is found again after it is moved or renamed.
    public var bookmark: Data
    /// Last known path, used for messages and as a fallback when the bookmark can't resolve.
    public var path: String
    public var settings: WallpaperSettings
    public var isPaused: Bool
    public var schema: Int

    public init(bookmark: Data, path: String, settings: WallpaperSettings, isPaused: Bool) {
        self.bookmark = bookmark
        self.path = path
        self.settings = settings
        self.isPaused = isPaused
        self.schema = Self.currentSchema
    }

    public var fileName: String { URL(fileURLWithPath: path).lastPathComponent }
}

/// Result of locating a stored wallpaper's file.
public struct ResolvedMedia: Equatable, Sendable {
    public let url: URL
    /// Non-nil when the bookmark was stale (file moved) and has been regenerated; save it.
    public let refreshedBookmark: Data?
}

/// Persists the applied wallpaper in `UserDefaults`. The defaults instance is injected so
/// tests use an isolated suite and never touch the app's real settings.
public final class ConfigurationStore {
    public static let defaultKey = "AppliedWallpaper.v1"

    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = ConfigurationStore.defaultKey) {
        self.defaults = defaults
        self.key = key
    }

    /// Returns the saved wallpaper, or nil if none is saved or the saved data is unreadable.
    public func load() -> StoredWallpaper? {
        guard let data = defaults.data(forKey: key) else { return nil }
        guard let stored = try? JSONDecoder().decode(StoredWallpaper.self, from: data),
              stored.schema <= StoredWallpaper.currentSchema,
              !stored.bookmark.isEmpty || !stored.path.isEmpty
        else { return nil }
        return stored
    }

    public func save(_ wallpaper: StoredWallpaper) throws {
        let data = try JSONEncoder().encode(wallpaper)
        defaults.set(data, forKey: key)
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }

    public var hasSavedWallpaper: Bool { load() != nil }

    /// Updates only the paused flag of the saved wallpaper, if one exists.
    public func setPaused(_ paused: Bool) {
        guard var stored = load() else { return }
        stored.isPaused = paused
        try? save(stored)
    }

    // MARK: File access

    /// Creates a stored record for a file, including a durable bookmark.
    public static func makeStoredWallpaper(url: URL, settings: WallpaperSettings, isPaused: Bool) throws -> StoredWallpaper {
        let data: Data
        do {
            data = try bookmark(for: url)
        } catch {
            throw MediaError.accessNotSaved(fileName: url.lastPathComponent)
        }
        return StoredWallpaper(bookmark: data, path: url.path, settings: settings, isPaused: isPaused)
    }

    public static func bookmark(for url: URL) throws -> Data {
        try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Locates the stored file: first via its bookmark (follows moves and renames),
    /// then via its last known path. Files moved to the Trash count as missing.
    public static func resolve(_ stored: StoredWallpaper, fileManager: FileManager = .default) -> Result<ResolvedMedia, MediaError> {
        var isStale = false
        if !stored.bookmark.isEmpty,
           let url = try? URL(resolvingBookmarkData: stored.bookmark,
                              options: [.withoutUI, .withoutMounting],
                              relativeTo: nil,
                              bookmarkDataIsStale: &isStale),
           isUsable(url, fileManager: fileManager) {
            let refreshed = (isStale || url.path != stored.path) ? try? bookmark(for: url) : nil
            return .success(ResolvedMedia(url: url, refreshedBookmark: refreshed))
        }

        let fallback = URL(fileURLWithPath: stored.path)
        if !stored.path.isEmpty, isUsable(fallback, fileManager: fileManager) {
            return .success(ResolvedMedia(url: fallback, refreshedBookmark: try? bookmark(for: fallback)))
        }
        return .failure(.fileNotFound(fileName: stored.fileName))
    }

    private static func isUsable(_ url: URL, fileManager: FileManager) -> Bool {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return false
        }
        return !url.standardizedFileURL.pathComponents.contains(".Trash")
    }
}
