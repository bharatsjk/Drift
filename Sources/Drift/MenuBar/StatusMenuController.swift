import AppKit
import SwiftUI
import DriftCore

@MainActor final class StatusMenuController: NSObject, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel = NSPopover()
    private let model: SettingsModel
    private let openSettings: () -> Void

    init(model: SettingsModel, openSettings: @escaping () -> Void) {
        self.model = model
        self.openSettings = openSettings
        super.init()
        panel.behavior = .transient
        panel.delegate = self
        item.button?.image = NSImage(systemSymbolName: "water.waves", accessibilityDescription: "Drift")
        item.button?.target = self
        item.button?.action = #selector(toggle)
    }

    func popoverDidClose(_ notification: Notification) { panel.contentViewController = nil }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if panel.isShown { panel.performClose(nil); return }
        panel.contentViewController = NSHostingController(rootView: QuickPanel(model: model) { [weak self] in
            self?.panel.performClose(nil)
            self?.openSettings()
        })
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }
}

struct QuickPanel: View {
    @Bindable var model: SettingsModel
    let open: () -> Void
    @State private var brightness: Double?
    var body: some View {
        VStack(spacing: 15) {
            HStack {
                Text("Drift").font(.system(size: 23, design: .serif)).italic()
                Spacer()
                if model.updates.release != nil { Button("Update") { model.about = true; open() } }
                Button("Studio", action: open)
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.help("Quit Drift")
            }
            if let url = model.session.appliedMedia, let settings = model.session.appliedSettings {
                HStack(spacing: 12) {
                    ClipPoster(url: url)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(url.deletingPathExtension().lastPathComponent).fontWeight(.medium).lineLimit(1)
                        Text(model.isPaused ? "Paused" : model.saving ? "Battery saver" : "On desktop").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { model.heart(url) } label: {
                        Image(systemName: model.clips.contains { $0.url == url && $0.favorite == true } ? "heart.fill" : "heart")
                    }.help("Toggle favorite")
                }
                HStack(spacing: 30) {
                    Button { model.skip(-1) } label: { Image(systemName: "backward.fill") }.help("Previous")
                    Button(action: model.togglePause) {
                        Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
                            .frame(width: 38,height: 38).foregroundStyle(.black).background(model.accent,in: Circle())
                    }.help("Play or pause")
                    Button { model.skip(1) } label: { Image(systemName: "forward.fill") }.help("Next")
                }.font(.title3).disabled(model.isApplying)
                HStack {
                    Image(systemName: "sun.min")
                    Slider(value: Binding(get: { brightness ?? settings.brightness }, set: { brightness = $0 }),
                           in: WallpaperSettings.brightnessRange, onEditingChanged: { editing in
                        if !editing, let value = brightness {
                            var updated = settings
                            updated.brightness = value
                            model.quickApply(Clip(url: url, settings: updated))
                            brightness = nil
                        }
                    }).accessibilityLabel("Desktop brightness")
                    Image(systemName: "sun.max")
                }.disabled(model.isApplying)
            } else { Button("Choose your first wallpaper", action: open) }
            ModePicker(model: model).disabled(model.isApplying)
            if let banner = model.banner { Text(banner.title).font(.caption).foregroundStyle(.orange) }
            HStack {
                Menu("Favorites") {
                    ForEach(model.available.filter { $0.favorite == true }) { clip in
                        Button(clip.url.lastPathComponent) { model.quickApply(clip) }
                    }
                }.fixedSize().disabled(!model.clips.contains { $0.favorite == true })
                Spacer()
                Button("Remove", action: model.removeWallpaper).disabled(!model.isLive)
            }
        }.buttonStyle(.plain).padding(18).frame(width: 320)
            .background(LinearGradient(colors: [model.accent.opacity(0.13), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
            .background(Color(red: 0.065, green: 0.065, blue: 0.077))
            .tint(model.accent).preferredColorScheme(.dark)
    }
}
