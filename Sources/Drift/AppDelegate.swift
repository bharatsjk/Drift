import AppKit
import AVFoundation
import DriftCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: AppCoordinator!
    private var settingsModel: SettingsModel!
    private var settingsWindow: SettingsWindowController!
    private var statusMenu: StatusMenuController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        DisplayPolicy.setIcon(UserDefaults.standard.string(forKey: "dockIcon") ?? "AppIcon")
        coordinator = AppCoordinator(store: ConfigurationStore(), wallpaper: WallpaperController())
        let loginItems = LoginItemController(service: SystemLoginItemService(),
                                             isInApplicationsFolder: SystemLoginItemService.isInApplicationsFolder)
        settingsModel = SettingsModel(coordinator: coordinator, loginItems: loginItems)
        settingsWindow = SettingsWindowController(model: settingsModel)
        statusMenu = StatusMenuController(model: settingsModel) { [weak self] in self?.showSettings() }
        installMainMenu()
        settingsModel.updates.start()

        // A failed playback (file deleted, drive ejected) brings the settings forward with the error.
        var hadIssue = false
        coordinator.addListener { [weak self] in
            guard let self else { return }
            let hasIssue = self.coordinator.issue != nil
            if hasIssue && !hadIssue { self.showSettings() }
            hadIssue = hasIssue
        }

        #if DEBUG
        DebugSnapshot.scheduleIfRequested(window: { [weak self] in self?.settingsWindow.window })
        if let path = ProcessInfo.processInfo.environment["DRIFT_DEBUG_OPEN"] {
            pendingOpenURLs = [URL(fileURLWithPath: path)]
        }
        if ProcessInfo.processInfo.environment["DRIFT_DEBUG_REPORT"] != nil {
            Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let player = self?.settingsModel.previewPlayer else { return print("preview: none") }
                    print(String(format: "preview t=%.2f rate=%.2f items=%d", player.currentTime().seconds, player.rate,
                                 (player as? AVQueuePlayer)?.items().count ?? 0))
                }
            }
        }
        if let delay = Double(ProcessInfo.processInfo.environment["DRIFT_DEBUG_CLOSE_AFTER"] ?? "") {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    self?.settingsWindow.window?.performClose(nil)
                    print("closed settings window")
                }
            }
        }
        #endif

        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = launchEvent?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        Task {
            let restored = await coordinator.restore()
            // Only a successful automatic login restore should stay in the menu bar.
            if (!atLogin || !restored) && pendingOpenURLs == nil && !settingsWindow.isVisible {
                showSettings()
            }
            openPendingURL()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    /// "Open With" / drag onto the app: loads the video into the editor for preview.
    /// It is never applied to the desktop until the user clicks Apply.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        pendingOpenURLs = urls
        guard settingsModel != nil else { return }
        openPendingURL()
    }

    private var pendingOpenURLs: [URL]?

    private func openPendingURL() {
        guard let url = pendingOpenURLs else { return }
        pendingOpenURLs = nil
        showSettings()
        settingsModel.handleDrop(url)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.prepareForTermination()
    }

    @objc func showSettings() {
        settingsWindow.present()
    }

    @objc func chooseVideo() {
        showSettings()
        settingsModel.chooseVideo()
    }

    /// Accessory apps don't show a menu bar, but key equivalents (⌘W, ⌘Q, ⌘O, ⌘,) still route here.
    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appMenu = NSMenu(title: "Drift")
        appMenu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Drift", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Drift", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Choose Video…", action: #selector(chooseVideo), keyEquivalent: "o").target = self
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let fileItem = NSMenuItem()
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        NSApp.mainMenu = mainMenu
    }
}
