import AppKit
import SwiftUI

/// Hosts the SwiftUI settings and tells the model when the preview is visible, covered,
/// minimized or closed so decoding stops whenever nobody can see it.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let model: SettingsModel

    init(model: SettingsModel) {
        self.model = model
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        hosting.sizingOptions = [.minSize]
        let window = NSWindow(contentViewController: hosting)
        window.title = "Drift"
        window.appearance = NSAppearance(named: .darkAqua)
        window.titleVisibility = .hidden
        window.backgroundColor = NSColor(calibratedRed: 0.062, green: 0.062, blue: 0.075, alpha: 1)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenNone]
        window.tabbingMode = .disallowed
        window.setContentSize(NSSize(width: 920, height: 580))
        window.center()
        window.setFrameAutosaveName("DriftSettingsWindow")
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func present() {
        guard let window else { return }
        NSApp.activate()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        model.setPreviewVisibility(.visible)
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func windowWillClose(_ notification: Notification) {
        model.setPreviewVisibility(.closed)
    }

    func windowDidMiniaturize(_ notification: Notification) {
        model.setPreviewVisibility(.closed)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        model.setPreviewVisibility(.visible)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window, window.isVisible, !window.isMiniaturized else { return }
        model.setPreviewVisibility(window.occlusionState.contains(.visible) ? .visible : .occluded)
    }
}
