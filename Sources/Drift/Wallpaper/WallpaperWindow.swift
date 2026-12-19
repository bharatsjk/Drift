import AppKit

/// Borderless, non-activating, click-through panel that sits above the system wallpaper and
/// below Finder's desktop icons, on every Space of the display it covers.
final class WallpaperWindow: NSPanel {
    /// One level below Finder's desktop icons; the system wallpaper is far below this.
    static let wallpaperLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)

    init(frame: NSRect) {
        super.init(contentRect: frame,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        isOpaque = true
        hasShadow = false
        backgroundColor = .black
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isFloatingPanel = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        tabbingMode = .disallowed
        isRestorable = false
        title = "Drift Wallpaper"
        setAccessibilityRole(.unknown)
        setFrame(frame, display: false)
        // Panel configuration can reset the window level. Assign it last.
        level = Self.wallpaperLevel
    }

    func showOnDesktop() {
        level = Self.wallpaperLevel
        orderBack(nil)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Never let AppKit nudge the frame below the menu bar; the wallpaper covers the full display.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
