import SwiftUI
import DriftCore

@MainActor @Observable final class UpdateCenter {
    var release: Release?
    var message = ""
    var checking = false
    private var timer: Timer?
    func start() {
        timer?.invalidate()
        guard DisplayPolicy.enabled("autoUpdates") else { return }
        let last = UserDefaults.standard.double(forKey: "checkedAt")
        let elapsed = Date().timeIntervalSince1970 - last
        let due = elapsed >= 86400 || elapsed < 0
        if due { check() }
        timer = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        if !due { timer?.fireDate = Date().addingTimeInterval(86400 - elapsed) }
        timer?.tolerance = 1800
    }

    func check() {
        guard !checking else { return }
        checking = true
        Task {
            defer { checking = false }
            do {
                let url = URL(string: "https://api.github.com/repos/bharatsjk/Drift/releases")!
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
                request.setValue("Drift-Mac", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                release = try Release.newest(data)
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "checkedAt")
                message = release == nil ? "You’re up to date." : "Update available"
            } catch { message = "Couldn’t check GitHub. Try again later." }
        }
    }

    func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "Drift-diagnostics.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let limit = DisplayPolicy.current
        let text = """
        Drift \(Release.current)
        Build \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "2")
        \(ProcessInfo.processInfo.operatingSystemVersionString)
        Displays: \(NSScreen.screens.count)
        Shared refresh limit: \(DisplayPolicy.refresh) Hz
        Playback limit: \(limit.fps) FPS
        Battery or Low Power Mode: \(DisplayPolicy.battery)
        Adaptive resolution: \(DisplayPolicy.enabled("adaptiveResolution"))
        Pause when covered: \(DisplayPolicy.enabled("pauseCovered"))
        """
        do { try text.write(to: url, atomically: true, encoding: .utf8) }
        catch { NSApp.presentError(error) }
    }
}

struct AboutDrift: View {
    @Environment(\.dismiss) var dismiss
    @AppStorage("autoUpdates") var automatic = true
    let updates: UpdateCenter
    var replayWelcome: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 68, height: 68)
                VStack(alignment: .leading) {
                    Text("Drift").font(.system(size: 32, design: .serif)).italic()
                    Text("1.0  ·  Public Beta 2  ·  Build 2").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Divider()
            Button {
                replayWelcome()
                dismiss()
            } label: {
                Label("Replay Welcome Screen", systemImage: "arrow.counterclockwise")
            }
            Toggle("Check GitHub for updates daily", isOn: $automatic)
                .onChange(of: automatic) { updates.start() }
            HStack {
                Button("Check now") { updates.check() }.disabled(updates.checking)
                if let release = updates.release {
                    Link("Get \(release.tag_name) ↗", destination: release.destination)
                } else { Text(updates.checking ? "Checking…" : updates.message).foregroundStyle(.secondary) }
            }
            Divider()
            Text("Privacy").font(.headline)
            Text("Video editing stays on your Mac. Update checks contact GitHub. Diagnostics contain system and playback settings, without video paths. Nothing is attached to a report automatically. GitHub issues are public.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Export diagnostics…") { updates.exportDiagnostics() }
            HStack(spacing: 20) {
                Link("Report a bug ↗", destination: URL(string:"https://github.com/bharatsjk/Drift/issues/new?title=Bug%3A%20&body=Drift%20Beta%202%0ASteps%20to%20reproduce%3A%0AExpected%3A%0AActual%3A")!)
                Link("Request a feature ↗", destination: URL(string:"https://github.com/bharatsjk/Drift/issues/new?title=Feature%3A%20")!)
                Link("Source ↗", destination: URL(string:"https://github.com/bharatsjk/Drift")!)
            }
            Text("Created by Jayden Bharatsingh").font(.caption).foregroundStyle(.secondary)
        }.padding(26).frame(width: 455).fixedSize(horizontal: false, vertical: true).background(Color(red: 0.075, green: 0.075, blue: 0.085)).preferredColorScheme(.dark)
    }
}

struct ModePicker: View {
    let model: SettingsModel
    @AppStorage("fpsLimit") var fps = 60
    @AppStorage("adaptiveFPS") var adaptive = true
    @AppStorage("adaptiveResolution") var resolution = true
    @AppStorage("alwaysEco") var eco = false
    @AppStorage("lighterEffects") var lighter = true
    var body: some View {
        HStack(spacing: 3) {
            ForEach(Mode.allCases, id: \.self) { mode in
                let selected = mode == .eco ? eco && fps == 24 && adaptive && resolution && lighter :
                    mode == .balanced ? !eco && fps == 60 && adaptive && resolution && lighter :
                    !eco && fps == 120 && !adaptive && !resolution && !lighter
                Button {
                    mode.install(in: .standard)
                    model.coordinator.wallpaper.checkPower()
                } label: {
                    Text(mode.rawValue).font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity).padding(.vertical, 7)
                        .background(selected ? Color.white.opacity(0.16) : .clear, in: Capsule())
                        .contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(3).background(.black.opacity(0.32), in: Capsule())
    }
}
