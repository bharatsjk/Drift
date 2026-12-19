import AppKit

/// Menu bar icon with Settings, Pause/Resume, Remove Wallpaper and Quit.
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let coordinator: AppCoordinator
    private let openSettings: () -> Void

    private let headerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private lazy var pauseItem = NSMenuItem(title: "Pause Wallpaper", action: #selector(togglePause), keyEquivalent: "p")
    private lazy var removeItem = NSMenuItem(title: "Remove Wallpaper", action: #selector(removeWallpaper), keyEquivalent: "")

    init(coordinator: AppCoordinator, openSettings: @escaping () -> Void) {
        self.coordinator = coordinator
        self.openSettings = openSettings
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "water.waves", accessibilityDescription: "Drift")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Drift"
        }

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        headerItem.isEnabled = false
        menu.addItem(headerItem)
        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        for item in [settings, pauseItem, removeItem] { item.target = self }
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(pauseItem)
        menu.addItem(removeItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Drift", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        coordinator.addListener { [weak self] in self?.refresh() }
        refresh()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
    }

    private func refresh() {
        let applied = coordinator.applied
        if let applied {
            let state = coordinator.isPaused ? "Paused" : (coordinator.wallpaper.saving ? "Battery saver" : "Playing")
            headerItem.title = "\(state): \(applied.url.lastPathComponent)"
        } else if coordinator.issue != nil {
            headerItem.title = "Wallpaper unavailable"
        } else {
            headerItem.title = "No video wallpaper"
        }
        pauseItem.title = coordinator.isPaused ? "Resume Wallpaper" : "Pause Wallpaper"
        pauseItem.isEnabled = applied != nil
        removeItem.isEnabled = coordinator.hasSavedWallpaper
        statusItem.button?.appearsDisabled = applied == nil || coordinator.isPaused
    }

    @objc private func showSettings() { openSettings() }
    @objc private func togglePause() { coordinator.togglePause() }
    @objc private func removeWallpaper() { coordinator.remove() }
}
