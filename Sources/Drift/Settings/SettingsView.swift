import DriftCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: SettingsModel
    @AppStorage("ambient") var ambient = true
    @State private var library = false
    @State private var replaying = false
    @AppStorage("finishedWelcome") var finished = false
    var gold: Color { ambient && model.hasDraft ? model.accent : defaultTint }
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            if let update = model.updates.release {
                Link("Drift \(update.tag_name) is available  ↗", destination: update.destination)
                    .font(.callout.weight(.medium)).padding(.top, 10)
            }
            if let banner = model.banner {
                BannerView(banner: banner, onChoose: model.chooseVideo, onDismiss: model.dismissBanner)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            Group {
                if model.hasDraft && !replaying {
                    if !finished && !model.isLive {
                        HStack {
                            Text("03   /   Ready to go live?").font(.headline)
                            Spacer()
                            Text("Choose Apply wallpaper below.").foregroundStyle(.secondary)
                        }.padding(.horizontal, 25).padding(.top, 12)
                    }
                    EditorView(model: model, isDropTargeted: isDropTargeted)
                } else {
                    DropZoneView(model: model, welcome: replaying || !finished, isTargeted: isDropTargeted,
                                 isValidating: model.isValidating,
                                 choose: model.chooseVideo)
                        .padding(20)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if replaying {
                HStack {
                    Text("Choosing a video replaces your draft. Apply to change the desktop.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Back to Studio") { replaying = false }
                        .keyboardShortcut(.cancelAction)
                        .buttonStyle(StudioButton())
                }.padding(.horizontal, 20).padding(.vertical, 12)
            } else {
                FooterView(library:$library, model:model)
            }
        }
        .onChange(of: model.isLive, initial: true) { if model.isLive { finished = true } }
        .sheet(isPresented: $model.about) {
            AboutDrift(updates: model.updates) { replaying = true }
        }
        .onChange(of: model.isValidating) {
            if replaying && !model.isValidating && model.banner == nil && model.hasDraft {
                replaying = false
            }
        }
        .sheet(isPresented:$library) {
            CollectionView(model:model)

        }
        .frame(minWidth: 860, idealWidth: 920, minHeight: 540, idealHeight: 580)
        .background { SilkBackdrop() }
        .tint(gold)
        .environment(\.artTint,gold)
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
        .animation(.snappy(duration: 0.25), value: model.banner)
        .animation(.snappy(duration: 0.25), value: model.hasDraft)
        .dropDestination(for: URL.self) { urls, _ in
            model.handleDrop(urls)
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
    }
}

// MARK: - Drop zone

private struct DropZoneView: View {
    @Environment(\.artTint) private var gold
    let model: SettingsModel
    let welcome: Bool
    let isTargeted: Bool
    let isValidating: Bool
    let choose: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: isTargeted ? "arrow.down.circle" : "water.waves")
                .font(.system(size: 44, weight: .ultraLight))
                .foregroundStyle(gold)
            Text(welcome ? "Welcome to Drift" : "Drift").font(.system(size: 52, weight: .medium, design: .serif)).italic()
            if welcome {
                Text("01    /    CHOOSE A PERFORMANCE MODE").tracking(1.5).font(.caption2)
                ModePicker(model: model).frame(width: 305)
                Text("Eco saves power. Balanced adapts. Performance favors detail.").foregroundStyle(.secondary)
                Text("02    /    ADD A VIDEO").tracking(1.5).font(.caption2).padding(.top, 6)
            }
            Text(isTargeted ? "Release to preview" : "Drop an MP4 or MOV here to preview it on your desktop.")
                .foregroundStyle(.secondary)

            if isValidating {
                ProgressView {
                    Text("Checking video…").foregroundStyle(.secondary)
                }
                .controlSize(.small)
                .frame(height: 32)
            } else {
                Button(action: choose) {
                    Text("Choose Video…").padding(.horizontal, 10)
                }
                .buttonStyle(StudioButton(primary: true))
                .controlSize(.large)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(isTargeted ? gold.opacity(0.08) : Color.primary.opacity(0.025))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(isTargeted ? gold : Color.white.opacity(0.12),
                              lineWidth: isTargeted ? 2 : 1)
        }
        .animation(.snappy(duration: 0.2), value: isTargeted)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Video drop area")
    }
}

// MARK: - Editor

private struct EditorView: View {
    @Environment(\.artTint) private var gold
    @Bindable var model: SettingsModel
    let isDropTargeted: Bool

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "water.waves").font(.title2).foregroundStyle(gold)
                    Text("Drift").font(.system(size: 30, weight: .medium, design: .serif)).italic()
                    Spacer()
                    if let url = model.session.draftMedia {
                        Button { model.heart(url) } label: {
                            Image(systemName: model.clips.contains { $0.url == url && $0.favorite == true } ? "heart.fill" : "heart")
                                .foregroundStyle(gold).padding(9).background(.white.opacity(0.06), in: Circle())
                        }.buttonStyle(.plain).keyboardShortcut("f").help("Favorite  ⌘F")
                    }
                }
                .foregroundStyle(.white.opacity(0.85))
                PreviewCard(model: model, isDropTargeted: isDropTargeted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                FileInfoRow(model: model)
            }
            .padding(.horizontal, 26).padding(.vertical, 18)
            InspectorView(model: model)
                .frame(width: 282)
                .background(.black.opacity(0.32))
                .overlay(alignment: .leading) { Divider() }
        }
    }
}

private struct PreviewCard: View {
    let model: SettingsModel
    let isDropTargeted: Bool

    var body: some View {
        ZStack {
            VideoSurface(player: model.previewPlayer, settings: model.draftSettings, cornerRadius: 16)

            if model.previewPlayer == nil || model.isPreviewLoading || model.isValidating {
                ProgressView()
                    .controlSize(.regular)
                    .tint(.white)
                    .colorScheme(.dark)
            }

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.black.opacity(0.55))
                    .overlay {
                        Label("Drop to replace", systemImage: "arrow.down.circle")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                    }
            }
        }
        .aspectRatio(model.displayAspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.44), radius: 16, y: 8)
        .accessibilityElement()
        .accessibilityLabel("Preview of \(model.draftFileName)")
        .help("Preview of how the video will look on your main display")
    }
}

private struct FileInfoRow: View {
    let model: SettingsModel

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "film")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.draftFileName)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(model.session.draftMedia?.path ?? "")
                if let info = model.draftInfo {
                    Text("\(info.formattedDimensions)  ·  \(info.formattedDuration)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Text(" ").font(.subheadline)
                }
            }
            Spacer()
            if model.isValidating {
                ProgressView().controlSize(.small)
            }
            Button(action: model.chooseVideo) {
                Label("Replace", systemImage: "arrow.triangle.2.circlepath").fixedSize()
            }
                .buttonStyle(StudioButton())
                .disabled(model.isValidating || model.isApplying)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Inspector

private struct InspectorView: View {
    @State private var tab = StudioTab.frame
    @Bindable var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(StudioTab.allCases, id: \.self) { page in
                    Button { tab = page } label: {
                        VStack(spacing: 5) {
                            Image(systemName: page.icon).font(.system(size: 15))
                            Text(page.rawValue).font(.system(size: 10, weight: .medium))
                        }.frame(maxWidth: .infinity).padding(.vertical, 9)
                         .foregroundStyle(tab == page ? model.accent : .secondary)
                         .background(tab == page ? model.accent.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 12))
                         .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(tab == page ? .isSelected : [])
                }
            }.padding(.horizontal, 12).padding(.top, 12)
            ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Divider()
                if tab == .frame {
                SliderRow(title: "Speed", icon: "speedometer", value: $model.speed,
                          range: WallpaperSettings.speedRange, valueText: model.draftSettings.formattedSpeed)
                SliderRow(title: "Brightness", icon: "sun.max", value: $model.brightness,
                          range: WallpaperSettings.brightnessRange, valueText: model.draftSettings.formattedBrightness)
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Text("Framing").fontWeight(.medium)
                    HStack(spacing: 8) {
                        ForEach(VideoScaling.allCases) { mode in
                            let selected = model.scaling == mode
                            Button {
                                model.scaling = mode
                            } label: {
                                Label(mode.title, systemImage: mode == .fill ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(StudioButton(primary: selected))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    Text(model.scaling == .fill ? "Fills the screen and crops the edges if needed." : "Keeps the full frame visible. Borders may appear.")
                        .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                }
                StudioTools(model:model,tab:tab)
            }.toggleStyle(.switch).padding(20)
            }.id(tab)
        }
    }
}

private struct SliderRow: View {
    @Environment(\.artTint) private var gold
    let title: String
    let icon: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let valueText: String

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: icon).foregroundStyle(gold).frame(width: 18)
                Text(title).fontWeight(.medium)
                Spacer()
                Text(valueText).monospacedDigit().foregroundStyle(gold)
            }
            Slider(value: $value, in: range) { Text(title) }
                .labelsHidden().accessibilityValue(valueText)
        }
    }
}

struct LoginItemRow: View {
    let loginItems: LoginItemController

    var body: some View {
        Toggle("Open at Login", isOn: Binding(
            get: { loginItems.isEnabled },
            set: { loginItems.setEnabled($0) }
        ))
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(loginItems.statusMessage)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: loginItems.needsAttention ? "exclamationmark.triangle.fill" : "info.circle")
                    .foregroundStyle(loginItems.needsAttention ? Color.orange : Color.secondary)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if loginItems.offersSystemSettings {
                Button("Open Login Items Settings…", action: loginItems.openSystemSettings)
                    .controlSize(.small)
            }
        }
    }
}

// MARK: - Footer

private struct FooterView: View {
    @Binding var library: Bool
    let model: SettingsModel

    var body: some View {
        HStack(spacing: 7) {
            Button { library = true } label: { Label("Library",systemImage:"rectangle.stack") }
                .help("Library and playlist").keyboardShortcut("l").disabled(model.isApplying)
            Button { model.about = true } label: { Image(systemName: "info.circle") }
                .help("About, updates and support").keyboardShortcut("i")
            StatusBadge(status: model.status)

            if model.isLive {
                Button(model.isPaused ? "Resume" : "Pause", action: model.togglePause)
                    .buttonStyle(StudioButton())
                    .keyboardShortcut("p")
                    .help(model.isPaused ? "Resume the desktop video" : "Pause the desktop video")
                Button(action: model.removeWallpaper) { Image(systemName: "trash") }
                    .buttonStyle(StudioButton())
                    .help("Remove Drift's wallpaper and show your system wallpaper")
            }

            Spacer()

            if model.hasDraft {
            if model.status == .unapplied {
                Button("Revert", action: model.revertToApplied)
                    .help("Discard changes and return to what's on your desktop")
            }
            Button("Reset", action: model.resetAdjustments)
                .disabled(!model.canReset)
                .help("Reset all video edits and layers")
            Button(action: model.apply) {
                if model.isApplying {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("Applying…")
                    }
                } else {
                    Label("Apply wallpaper", systemImage: "checkmark")
                }
            }
            .buttonStyle(StudioButton(primary: true))
            .keyboardShortcut(.defaultAction)
            .disabled(!model.canApply)
            .help("Set this video as your desktop wallpaper")
            } else {
                Text("BETA  02").font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(1.6).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .buttonStyle(StudioButton()).background(.black.opacity(0.35))
        .overlay(alignment: .top) { Divider() }
    }
}

private struct StatusBadge: View {
    let status: SettingsModel.Status

    private var info: (String, Color) {
        switch status {
        case .notApplied: ("Not on desktop", .secondary)
        case .live: ("Live on desktop", .green)
        case .saving: ("Battery saver", .yellow)
        case .paused: ("Paused on desktop", .yellow)
        case .unapplied: ("Unapplied changes", .orange)
        }
    }

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(info.1)
                .frame(width: 8, height: 8)
                .shadow(color: info.1.opacity(0.6), radius: status == .live ? 3 : 0)
            Text(info.0)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(.trailing, 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Banner

private struct BannerView: View {
    let banner: SettingsModel.Banner
    let onChoose: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: banner.style == .error ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(banner.style == .error ? Color.red : Color.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(banner.title).font(.headline)
                if let message = banner.message {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Button("Choose Video…", action: onChoose)
                .controlSize(.small)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(StudioButton())
            .controlSize(.small)
            .help("Dismiss")
            .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill((banner.style == .error ? Color.red : Color.orange).opacity(0.10))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder((banner.style == .error ? Color.red : Color.orange).opacity(0.25), lineWidth: 1)
        }
    }
}

let defaultTint = Color(red: 0.98, green: 0.83, blue: 0.60)

struct StudioButton: ButtonStyle {
    @Environment(\.artTint) private var gold
    @Environment(\.isEnabled) private var enabled
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(primary ? Color.black : Color.white)
            .padding(.horizontal, 13).frame(height: 32)
            .background(primary ? gold : .white.opacity(0.08), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.1)))
            .opacity(enabled ? (configuration.isPressed ? 0.68 : 1) : 0.46)
            .contentShape(Capsule())
    }
}

// Static vector threads keep the backdrop crisp without an extra animation loop.
private struct SilkBackdrop: View {
    @Environment(\.artTint) private var gold
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            for index in 0..<76 {
                let t = CGFloat(index) / 75
                var line = Path()
                line.move(to: CGPoint(x: -1, y: h * (0.24 + t * 0.64)))
                line.addCurve(to: CGPoint(x: w * 1.06, y: h * (0.94 - t * 0.85)),
                              control1: CGPoint(x: w * 0.28, y: h * (1.82 - t * 0.94)),
                              control2: CGPoint(x: w * 0.52, y: h * (-0.98 + t * 1.68)))
                context.stroke(line, with: .linearGradient(Gradient(colors: [gold.opacity(0.25), .clear, gold.opacity(0.16)]),
                    startPoint: .zero, endPoint: CGPoint(x: w, y: h)), lineWidth: 0.65)
            }
        }
        .background(RadialGradient(colors: [gold.opacity(0.16), .clear],
                                   center: .bottomLeading, startRadius: 0, endRadius: 560))
        .background(Color(red: 0.062, green: 0.062, blue: 0.075))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct TintKey: EnvironmentKey { static let defaultValue = defaultTint }
extension EnvironmentValues {
    var artTint: Color {
        get { self[TintKey.self] }
        set { self[TintKey.self] = newValue }
    }
}
