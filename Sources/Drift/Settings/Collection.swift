import AVFoundation
import DriftCore
import SwiftUI
import UniformTypeIdentifiers

struct Recipe: Codable {
  let version: Int
  let settings: WallpaperSettings
}

enum Artwork {
  static func frame(_ url: URL) async -> CGImage? {
    let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
    g.maximumSize = CGSize(width: 320, height: 180)
    g.appliesPreferredTrackTransform = true
    return try? await g.image(at: .zero).image
  }
  static func tint(_ image: CGImage) -> Color {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    var pixels = [UInt8](repeating: 0, count: 32 * 32 * 4)
    pixels.withUnsafeMutableBytes { bytes in
      let ctx = CGContext(
        data: bytes.baseAddress, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      ctx?.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 32))
    }
    var buckets = [Int: Double]()
    for i in stride(from: 0, to: pixels.count, by: 4) {
      let c = NSColor(
        srgbRed: Double(pixels[i]) / 255, green: Double(pixels[i + 1]) / 255,
        blue: Double(pixels[i + 2]) / 255, alpha: 1)
      if c.brightnessComponent > 0.15 && c.saturationComponent > 0.14 {
        buckets[Int(c.hueComponent * 36), default: 0] +=
          c.saturationComponent * c.brightnessComponent
      }
    }
    guard let peak = buckets.max(by: { $0.value < $1.value }) else {
      return Color(red: 0.77, green: 0.85, blue: 0.96)
    }
    return Color(hue: (Double(peak.key) + 0.5) / 36, saturation: 0.36, brightness: 1)
  }
}

extension SettingsModel {
  func remember(_ url: URL, _ settings: WallpaperSettings, overwrite: Bool = true) {
    if let index = clips.firstIndex(where: { $0.url == url }) {
      if overwrite && clips[index].settings != settings { clips[index].settings = settings }
    } else {
      clips.append(Clip(url: url, settings: settings))
    }
  }

  func artwork(_ url: URL) {
    Task {
      let image = await Artwork.frame(url)
      guard session.draftMedia == url else { return }
      accent = image.map(Artwork.tint) ?? defaultTint
    }
  }

  func rotationTick() {
    let seconds = UserDefaults.standard.integer(forKey: "rotation")
    guard seconds > 0, coordinator.wallpaper.canRotate, !isApplying, !isValidating,
      !session.hasUnappliedChanges, let current = coordinator.applied
    else { return }
    let list = clips.filter { $0.queued && FileManager.default.fileExists(atPath: $0.url.path) }
    guard !list.isEmpty else { return }
    let index = ((list.firstIndex(where: { $0.url == current.url }) ?? -1) + 1) % list.count
    let next = list[index]
    guard next.url != current.url else { return }
    isApplying = true
    Task {
      defer { isApplying = false }
      do {
        try await coordinator.apply(url: next.url, settings: next.settings)
        if session.draftMedia == current.url && session.draftSettings == current.settings {
          revertToApplied()
        }
      } catch { report(error) }
    }
  }

  func report(_ error: Error) {
    banner = Banner(
      style: .error, title: "Drift couldn’t complete that action",
      message: error.localizedDescription)
  }

  func recipe(export: Bool) {
    if export {
      let panel = NSSavePanel()
      panel.allowedContentTypes = [.json]
      panel.nameFieldStringValue = "Drift recipe.json"
      guard panel.runModal() == .OK, let url = panel.url else { return }
      do {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Recipe(version: 1, settings: draftSettings)).write(
          to: url, options: .atomic)
      } catch { report(error) }
    } else {
      let panel = NSOpenPanel()
      panel.allowedContentTypes = [.json]
      guard panel.runModal() == .OK, let url = panel.url else { return }
      do {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 65537) ?? Data()
        guard data.count <= 65536,
          let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          let fields = dict["settings"] as? [String: Any], fields["speed"] is NSNumber,
          fields["brightness"] is NSNumber, fields["scaling"] is String
        else { throw CocoaError(.fileReadCorruptFile) }
        let recipe = try JSONDecoder().decode(Recipe.self, from: data)
        guard recipe.version == 1 else { throw CocoaError(.fileReadUnsupportedScheme) }
        session.draftSettings = recipe.settings
        reloadPreview()
      } catch { report(error) }
    }
  }

  func lockScreen() {
    guard let video = session.draftMedia else { return }
    var components = URLComponents(string: "vidwallhub://open")
    components?.queryItems = [URLQueryItem(name: "file", value: video.path)]
    guard let link = components?.url, NSWorkspace.shared.urlForApplication(toOpen: link) != nil,
      NSWorkspace.shared.open(link)
    else {
      banner = Banner(
        style: .warning, title: "Vidwall Hub is required",
        message: "Install the optional helper from the link in the Desktop tab, then try again.")
      return
    }
  }
}

extension SettingsModel {
    var available: [Clip] { clips.filter { FileManager.default.fileExists(atPath: $0.url.path) } }
    func heart(_ url: URL) {
        guard let i = clips.firstIndex(where: { $0.url == url }) else { return }
        clips[i].favorite = clips[i].favorite != true
    }

    func relink(_ clip: Clip) {
        let panel = NSOpenPanel()
        panel.title = "Locate " + clip.url.lastPathComponent
        panel.allowedContentTypes = VideoValidator.supportedContentTypes
        panel.prompt = "Relink"
        if panel.runModal() == .OK, let url = panel.url { load(url, replacing: clip.url) }
    }

    func skip(_ delta: Int) {
        let list = available
        guard !list.isEmpty else { return }
        let current = list.firstIndex { $0.url == session.appliedMedia } ?? (delta > 0 ? -1 : 0)
        quickApply(list[(current + delta + list.count) % list.count])
    }

    func quickApply(_ clip: Clip) {
        guard !isApplying, !isValidating else { return }
        let before = session
        isApplying = true
        Task {
            defer { isApplying = false }
            do {
                _ = try await VideoValidator.validate(clip.url)
                try await coordinator.apply(url: clip.url, settings: clip.settings)
                if !before.hasUnappliedChanges && before.draftMedia == session.draftMedia &&
                    before.draftSettings == session.draftSettings { revertToApplied() }
            } catch { report(error) }
        }
    }
}
