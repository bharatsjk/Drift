import Foundation

/// Tracks the settings window's draft separately from what is applied to the desktop.
/// Preview edits only change the draft; the desktop changes only when `markApplied` runs
/// after a successful Apply.
public struct EditorSession: Equatable, Sendable {
    public private(set) var appliedMedia: URL?
    public private(set) var appliedSettings: WallpaperSettings?
    public private(set) var draftMedia: URL?
    public var draftSettings: WallpaperSettings

    public init(draftSettings: WallpaperSettings = .default) {
        self.draftSettings = draftSettings
    }

    public var isLive: Bool { appliedMedia != nil }

    /// True when the draft differs from the desktop and could be applied.
    public var hasUnappliedChanges: Bool {
        guard let draftMedia else { return false }
        guard let appliedMedia, let appliedSettings else { return true }
        return !Self.sameFile(draftMedia, appliedMedia) || draftSettings != appliedSettings
    }

    public var canApply: Bool { hasUnappliedChanges }

    /// Reset restores default adjustments in the draft (it does not touch the desktop).
    public var canReset: Bool { draftMedia != nil && draftSettings != .default }

    public var draftDiffersOnlyInSettings: Bool {
        guard let draftMedia, let appliedMedia else { return false }
        return Self.sameFile(draftMedia, appliedMedia) && draftSettings != appliedSettings
    }

    /// A newly validated video becomes the draft; adjustments carry over.
    public mutating func selectMedia(_ url: URL) {
        draftMedia = url
    }

    public mutating func resetAdjustments() {
        draftSettings = .default
    }

    /// Discards draft edits and returns to what's on the desktop.
    public mutating func revertToApplied() {
        guard let appliedMedia, let appliedSettings else { return }
        draftMedia = appliedMedia
        draftSettings = appliedSettings
    }

    /// Records what is now on the desktop. If nothing was being edited, the draft adopts it.
    public mutating func markApplied(media: URL?, settings: WallpaperSettings?) {
        appliedMedia = media
        appliedSettings = media == nil ? nil : (settings ?? .default)
        if draftMedia == nil, let media {
            draftMedia = media
            draftSettings = settings ?? .default
        }
    }

    public static func sameFile(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL.resolvingSymlinksInPath() == b.standardizedFileURL.resolvingSymlinksInPath()
    }
}
