import DriftCore
import SwiftUI

enum StudioTab: String, CaseIterable {
  case frame = "Playback"
  case color = "Color"
  case layers = "Layers"
  case desktop = "Desktop"
  var icon: String {
    switch self {
    case .frame: "film"
    case .color: "camera.filters"
    case .layers: "square.3.layers.3d"
    case .desktop: "display"
    }
  }
}

struct StudioTools: View {
  @Bindable var model: SettingsModel
  let tab: StudioTab
  @AppStorage("allDisplays") var all = false
  @AppStorage("saveBattery") var battery = false
  @AppStorage("ambient") var ambient = true
  @AppStorage("alwaysEco") var alwaysEco = false
  @AppStorage("adaptiveFPS") var adaptiveFPS = true
  @AppStorage("adaptiveResolution") var adaptiveResolution = true
  @AppStorage("lighterEffects") var lighterEffects = true
  @AppStorage("pauseCovered") var pauseCovered = true
  @AppStorage("releaseHidden") var releaseHidden = true
  @AppStorage("fpsLimit") var fps = 60
  @AppStorage("dockIcon") var icon = "AppIcon"
  @State private var refresh = DisplayPolicy.refresh
  var s: Studio { model.draftSettings.studio }

  @ViewBuilder func dial(_ d: Dial, _ name: String) -> some View {
    let duration = model.draftInfo?.duration ?? 1
    let trim = d == .start || d == .end
    let step = trim ? max(0.001, 0.25 / max(duration, 0.25)) : 0.01
    let range =
      d == .start
      ? 0...max(0.001, s[.end] - step) : d == .end ? min(0.999, s[.start] + step)...1 : d.limits
    let text =
      trim
      ? String(format: "%.2f s", s[d] * duration)
      : d == .blend ? String(format: "%.2f s", s.loop(duration).fade) : String(format: "%.2f", s[d])
    VStack(spacing: 5) {
      HStack {
        Text(name)
        Spacer()
        Text(text).monospacedDigit().foregroundStyle(.tint)
      }
      Slider(value: Binding(get: { s[d] }, set: { model.adjust(d, $0) }), in: range)
        .accessibilityLabel(name).accessibilityValue(text)
    }
  }

  func toggle(_ d: Dial, _ title: String) -> some View {
    Toggle(title, isOn: Binding(get: { s[d] > 0 }, set: { model.adjust(d, $0 ? 1 : 0) }))
  }

  func preset(_ name: String, _ values: [Double]) -> some View {
    Button(name) {
      for (d, v) in zip(Studio.colors, values) { model.adjust(d, v) }
    }.buttonStyle(StudioButton())
  }

  @ViewBuilder var body: some View {
    switch tab {
    case .frame:
      Text("Loop").font(.headline)
      dial(.start, "In")
      dial(.end, "Out")
      dial(.blend, "Crossfade")
      Text("A crossfade overlaps the beginning and end by up to 45% of the cut.").note()
      Divider()
      dial(.zoom, "Zoom")
      if s[.zoom] > 1 {
        dial(.horizontal, "Horizontal")
        dial(.vertical, "Vertical")
      }
    case .color:
      HStack {
        preset("Clean", [0, 1, 1, 0, 0, 0, 0, 0])
        preset("Amber", [0.12, 1.08, 1.1, 0.55, 0.12, 0.15, 0.32, 0])
      }
      HStack {
        preset("Glacier", [0.08, 1.1, 0.76, -0.6, 0, 0.14, 0.26, 0])
        preset("Noir", [-0.1, 1.3, 0, 0, 0.35, 0, 0.63, 0])
      }
      ForEach(Studio.colors, id: \.rawValue) { d in
        dial(d, d == .motion ? "Motion blur" : d == .grain ? "Film grain" : d.rawValue.capitalized)
      }
    case .layers:
      toggle(.clock, "Clock")
      if s[.clock] > 0 {
        toggle(.hour12, "12-hour time")
        toggle(.darkClock, "Black lettering")
        toggle(.depth, "Behind subjects")
        Text("Depth estimates the foreground from moving frames. It can affect battery life.")
          .note()
        dial(.clockSize, "Size")
        dial(.clockX, "Left to right")
        dial(.clockY, "Bottom to top")
      }
      Divider()
      toggle(.visualizer, "Audio visualizer")
      Text("Shows the video’s audio levels. Playback stays muted.").note()
      dial(.particles, "Spark density")
      Text("Move the pointer over the wallpaper to guide the sparks.").note()
    case .desktop:
      Text("Performance").font(.headline)
      ModePicker(model: model)
      Text("Eco limits video to 24 FPS and 1080p. Balanced adapts to power. Performance keeps native quality up to 120 FPS.").note()
      Divider()
      Toggle("Ambient colors", isOn: $ambient)
      Toggle("Mirror on all displays", isOn: $all).onChange(of: all) {
        refresh = DisplayPolicy.refresh
        model.coordinator.wallpaper.syncDisplays()
      }
      DisclosureGroup("Playback details") {
      VStack(alignment: .leading, spacing: 14) {
      Picker("FPS limit", selection: Binding(get: { fps == 120 && refresh < 120 ? 60 : fps },
                                              set: { alwaysEco = false; fps = $0; model.coordinator.wallpaper.checkPower() })) {
        ForEach(refresh >= 120 ? [24, 30, 60, 120] : [24, 30, 60], id: \.self) { rate in
          Text("\(rate) FPS").tag(rate)
        }
      }.onChange(of: fps) { model.coordinator.wallpaper.checkPower() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
          refresh = DisplayPolicy.refresh
        }
      Text("Mirroring uses the slowest display. 120 FPS requires a 120 Hz or faster display.").note()
      Toggle("Adaptive FPS", isOn: $adaptiveFPS).onChange(of: adaptiveFPS) {
        model.coordinator.wallpaper.checkPower()
      }
      Text(adaptiveFPS ? "Limits playback to 24 FPS on battery or in Low Power Mode." : "Uses your FPS limit on all power sources.").note()
      Toggle("Adaptive resolution", isOn: $adaptiveResolution).onChange(of: adaptiveResolution) {
        model.coordinator.wallpaper.checkPower()
      }
      Text(alwaysEco ? "Eco limits the long edge to 1920 pixels on all power sources." : "On battery, limit rendered video to 1920 pixels on the long edge.").note()
      Toggle(alwaysEco ? "Lighter effects" : "Lighter effects on battery", isOn: $lighterEffects).onChange(of: lighterEffects) {
        NotificationCenter.default.post(name: DisplayPolicy.changed, object: nil)
      }
      Toggle("Pause when covered", isOn: $pauseCovered).onChange(of: pauseCovered) {
        model.coordinator.wallpaper.checkPower()
      }
      if pauseCovered {
        Toggle("Release hidden video", isOn: $releaseHidden).onChange(of: releaseHidden) {
          model.coordinator.wallpaper.checkPower()
        }
        Text("After 30 seconds fully covered, unload the video. It restarts when visible.").note()
      }
      }.padding(.top, 10)
      }
      Picker("Dock icon", selection: $icon) {
        Text("Dusk").tag("AppIcon")
        Text("Aurora").tag("Aurora")
      }.onChange(of: icon) { DisplayPolicy.setIcon(icon) }
      Toggle("Pause on battery", isOn: $battery).onChange(of: battery) {
        model.coordinator.wallpaper.checkPower()
      }
      Text("Pauses the desktop on battery or in Low Power Mode. The editor stays available.").note()
      LoginItemRow(loginItems: model.loginItems)
      Divider()
      Text("Wallpaper recipe").font(.headline)
      HStack {
        Button("Import") { model.recipe(export: false) }
        Button("Export") { model.recipe(export: true) }
      }.buttonStyle(StudioButton())
      Text("Share settings as JSON without the video or its location.").note()
      Divider()
      Text("Animated lock screen").font(.headline)
      Text(
        "Vidwall Hub imports the original file and changes the system wallpaper configuration on macOS 26–27. Drift’s edits stay in Drift."
      ).note()
      Button("Import via Vidwall Hub") { model.lockScreen() }.buttonStyle(StudioButton())
      Link(
        "About Vidwall Hub ↗", destination: URL(string: "https://wangchujiang.com/vidwall-hub/")!)
    }
  }
}

extension Text {
  func note() -> some View {
    font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }
}

struct ClipPoster: View {
  let url: URL
  @State var frame: CGImage?
  var body: some View {
    ZStack {
      Color.black
      if let frame {
        Image(decorative: frame, scale: 1).resizable().scaledToFill()
      } else {
        Image(systemName: "film")
      }
    }.frame(width: 90, height: 54).clipShape(RoundedRectangle(cornerRadius: 8))
      .task(id: url) { frame = await Artwork.frame(url) }
  }
}

struct CollectionView: View {
  @Bindable var model: SettingsModel
  @Environment(\.dismiss) var dismiss
  @AppStorage("rotation") var rotation = 0
  @State private var filter = "All"
  var visible: [Clip] {
    switch filter {
    case "Favorites": return model.clips.filter { $0.favorite == true }
    case "Recent": return model.clips.filter { $0.lastUsed != nil }.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
    default: return model.clips
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Library").font(.system(size: 28, design: .serif))
        Spacer()
        Button("Add video…") {
          dismiss()
          model.chooseVideo()
        }
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
      }
      HStack {
        Text("Playlist").font(.headline)
        Spacer()
        Picker("Change every", selection: $rotation) {
          Text("Off").tag(0)
          Text("30 seconds").tag(30)
          Text("5 minutes").tag(300)
          Text("30 minutes").tag(1800)
          Text("1 hour").tag(3600)
        }.fixedSize().onChange(of: rotation) { model.scheduleRotation(reset: true) }
      }
      Text(
        "Check clips to rotate in library order. Editing or pausing stops rotation. Removing a clip keeps its file on disk."
      ).note()
      Picker("Show", selection: $filter) {
        ForEach(["All", "Recent", "Favorites"], id: \.self) { Text($0).tag($0) }
      }.labelsHidden().pickerStyle(.segmented)
      ScrollView {
        if visible.isEmpty { Text(filter == "Favorites" ? "Tap a heart to save a favorite." : "No wallpapers here yet.").foregroundStyle(.secondary).padding(32) }
        LazyVStack(spacing: 12) {
          ForEach(visible) { clip in
            let missing = !FileManager.default.fileExists(atPath: clip.url.path)
            HStack {
              Button {
                if let i = model.clips.firstIndex(where: { $0.id == clip.id }) {
                  model.clips[i].queued.toggle()
                }
              } label: {
                Image(systemName: clip.queued ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(clip.queued ? model.accent : Color.secondary)
              }.buttonStyle(.plain).accessibilityLabel(
                clip.queued ? "Remove from playlist" : "Add to playlist")
              Button {
                dismiss()
                if missing { model.relink(clip) } else { model.load(clip.url) }
              } label: {
                HStack {
                  ClipPoster(url: clip.url)
                  VStack(alignment: .leading, spacing: 5) {
                    Text(clip.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    if missing { Text("Locate missing video…").foregroundStyle(.orange).font(.caption) }
                  }
                  Spacer()
                }.contentShape(Rectangle())
              }.buttonStyle(.plain).help(clip.url.path)
              Button { model.heart(clip.url) } label: {
                Image(systemName: clip.favorite == true ? "heart.fill" : "heart").foregroundStyle(model.accent)
              }.buttonStyle(.plain).help("Toggle favorite")
              Button {
                model.clips.removeAll { $0.id == clip.id }
              } label: {
                Image(systemName: "minus.circle")
              }.buttonStyle(.plain).help("Forget video")
            }
            Divider()
          }
        }
      }
    }.padding(24).frame(width: 540, height: 440)
  }
}
