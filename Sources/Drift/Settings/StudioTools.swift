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
      Toggle("Ambient colors", isOn: $ambient)
      Toggle("Mirror on all displays", isOn: $all).onChange(of: all) {
        model.coordinator.wallpaper.syncDisplays()
      }
      Toggle("Battery saver", isOn: $battery).onChange(of: battery) {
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
        }.fixedSize().onChange(of: rotation) { model.elapsed = 0 }
      }
      Text(
        "Check videos to rotate in library order. Apply a wallpaper to start. Editing or pausing suspends rotation. Removing a reference keeps the file on disk."
      ).note()
      ScrollView {
        LazyVStack(spacing: 12) {
          ForEach(model.clips) { clip in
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
                model.load(clip.url)
              } label: {
                HStack {
                  ClipPoster(url: clip.url)
                  Text(clip.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                  Spacer()
                }.contentShape(Rectangle())
              }.buttonStyle(.plain).help(clip.url.path)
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
