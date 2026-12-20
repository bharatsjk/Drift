import AppKit
import DriftCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct Transfer: Identifiable {
  let id = UUID()
  let source: URL
  let pack: DriftPack?
  let recipe: Recipe?
  let exported: Bool
}

extension SettingsModel {
  func members(_ id: UUID?) -> [Clip] {
    guard let id else { return clips }
    return clips.filter { $0.folders?.contains(id) == true }
  }

  func membership(_ url: URL, _ id: UUID, add: Bool) {
    guard let index = clips.firstIndex(where: { $0.url == url }) else { return }
    var ids = clips[index].folders ?? []
    if add {
      ids.insert(id)
    } else {
      ids.remove(id)
      if let i = albums.firstIndex(where: { $0.id == id && $0.cover == url }) {
        albums[i].cover = nil
      }
    }
    clips[index].folders = ids
  }

  func forget(_ clip: Clip) {
    for i in albums.indices where albums[i].cover == clip.url { albums[i].cover = nil }
    clips.removeAll { $0.id == clip.id }
  }

  func chooseFiles() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes =
      VideoValidator.supportedContentTypes
      + ["driftpack", "driftwall", "driftrecipe"].compactMap { UTType(filenameExtension: $0) }
    panel.allowsMultipleSelection = true
    if panel.runModal() == .OK { addFiles(panel.urls, to: selectedAlbum) }
  }

  func addFiles(_ urls: [URL], to folder: UUID?) {
    guard !transferring, transfer == nil, !urls.isEmpty else { return }
    libraryMessage = ""
    transferring = true
    Task {
      defer { transferring = false }
      let url = urls[0]
      let ext = url.pathExtension.lowercased()
      do {
        if urls.count == 1 && ["driftpack", "driftwall"].contains(ext) {
          let pack = try await Task.detached { try DriftPack.inspect(url) }.value
          guard ext != "driftwall" || pack.entries.count == 1 else {
            throw CocoaError(.fileReadCorruptFile)
          }
          transfer = Transfer(source: url, pack: pack, recipe: nil, exported: false)
          return
        }
        if urls.count == 1 && ext == "driftrecipe" {
          let f = try FileHandle(forReadingFrom: url)
          defer { try? f.close() }
          guard let data = try f.read(upToCount: 65537), data.count <= 65536 else {
            throw CocoaError(.fileReadCorruptFile)
          }
          let recipe = try JSONDecoder().decode(Recipe.self, from: data)
          guard recipe.version == 1 else { throw CocoaError(.fileReadUnsupportedScheme) }
          transfer = Transfer(source: url, pack: nil, recipe: recipe, exported: false)
          return
        }
        var valid = Set<URL>()
        var failed = [String]()
        var result = [URL]()
        for file in urls where !valid.contains(file) {
          do {
            _ = try await VideoValidator.validate(file)
            valid.insert(file)
            result.append(file)
          } catch { failed.append(file.lastPathComponent) }
        }
        var updated = clips
        for file in result {
          if !updated.contains(where: { $0.url == file }) {
            updated.append(Clip(url: file, settings: .default))
          }
          if let folder, let i = updated.firstIndex(where: { $0.url == file }) {
            updated[i].folders = (updated[i].folders ?? []).union([folder])
          }
        }
        clips = updated
        libraryMessage =
          failed.isEmpty
          ? "Added \(result.count) video(s)."
          : "Skipped \(failed.count) file(s) including \(failed[0]). Import packs individually."
      } catch { libraryMessage = error.localizedDescription }
    }
  }

  func accept(_ item: Transfer) {
    guard !transferring, !item.exported else { return }
    if let recipe = item.recipe, hasDraft {
      session.draftSettings = recipe.settings
      reloadPreview()
      transfer = nil
      libraryVisible = false
      return
    }
    guard let pack = item.pack else { return }
    transferring = true
    Task {
      defer { transferring = false }
      do {
        let root = try FileManager.default.url(
          for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        .appendingPathComponent("Drift/Imports")
        let (album, list) = try await pack.unpack(item.source, into: root) { file in
          _ = try await VideoValidator.validate(file)
        }
        albums.append(album)
        clips.append(contentsOf: list)
        selectedAlbum = album.id
        libraryMessage = "Imported \(list.count) video(s)."
      } catch { libraryMessage = "Import failed. " + error.localizedDescription }
      transfer = nil
    }
  }

  func export(_ album: Album, _ list: [Clip], as ext: String) {
    guard !transferring, !list.isEmpty else { return }
    guard list.count <= 500 else {
      libraryMessage = "Split this folder into packs of 500 videos or fewer."
      return
    }
    var album = album
    album.name = String(album.name.prefix(100))
    let exportAlbum = album
    let panel = NSSavePanel()
    panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .data]
    panel.nameFieldStringValue =
      album.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
      + "." + ext
    panel.message =
      ext == "driftrecipe"
      ? "Settings only. No video included."
      : "Includes the full original videos, including audio, metadata and footage outside your trims. Only share media you have permission to distribute."
    guard panel.runModal() == .OK, let out = panel.url, out.pathExtension.lowercased() == ext else {
      return
    }
    libraryMessage = ""
    transferring = true
    Task {
      defer { transferring = false }
      do {
        if ext == "driftrecipe" {
          let recipe = Recipe(version: 1, settings: list[0].settings)
          try JSONEncoder().encode(recipe).write(to: out, options: .atomic)
          transfer = Transfer(source: out, pack: nil, recipe: recipe, exported: true)
        } else {
          let pack = try await Task.detached(priority: .utility) {
            var thumbnails = [Data?]()
            for clip in list {
              try VideoValidator.checkFile(clip.url)
              if let image = await Artwork.frame(clip.url) {
                let data = NSBitmapImageRep(cgImage: image).representation(
                  using: .jpeg, properties: [.compressionFactor: 0.65])
                thumbnails.append((data?.count ?? 0) <= 100000 ? data : nil)
              } else {
                thumbnails.append(nil)
              }
            }
            let result = try DriftPack(album: exportAlbum, clips: list, thumbnails: thumbnails)
            try result.write(list, to: out)
            return result
          }.value
          transfer = Transfer(source: out, pack: pack, recipe: nil, exported: true)
        }
      } catch { libraryMessage = error.localizedDescription }
    }
  }
}

struct TransferView: View {
  let item: Transfer
  @Bindable var model: SettingsModel
  @State private var link = ""
  @State private var mailError = false
  func email(_ value: Any) {
    guard let service = NSSharingService(named: .composeEmail),
      service.canPerform(withItems: [value])
    else {
      mailError = true
      return
    }
    service.subject = item.pack?.title ?? "Drift recipe"
    service.perform(withItems: [value])
  }
  func preview(_ data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(
      source, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: 180,
      ] as CFDictionary)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(item.exported ? "Ready to share" : "Review import").font(.title2.bold())
      if let pack = item.pack {
        Text(pack.title).font(.title).lineLimit(1)
        if !pack.creator.isEmpty { Text(pack.creator).lineLimit(1) }
        if !pack.summary.isEmpty { Text(pack.summary).lineLimit(3).foregroundStyle(.secondary) }
        Text(
          "\(pack.entries.count) \(pack.entries.count == 1 ? "video" : "videos")  ·  "
            + ByteCountFormatter.string(fromByteCount: Int64(pack.bytes), countStyle: .file)
        ).foregroundStyle(.secondary)
        ScrollView {
          LazyVStack(alignment: .leading) {
            ForEach(pack.entries.indices, id: \.self) { i in
              let entry = pack.entries[i]
              HStack {
                if let data = entry.thumbnail, let image = preview(data) {
                  Image(decorative: image, scale: 1).resizable().scaledToFit().frame(
                    width: 78, height: 44)
                } else {
                  Image(systemName: "film")
                }
                Text(entry.name).lineLimit(1).truncationMode(.middle)
                Spacer()
                if i == pack.cover { Image(systemName: "photo").help("Folder cover") }
              }
            }
          }
        }.frame(height: min(145, CGFloat(pack.entries.count) * 52))
        if item.exported {
          Text("Includes full originals, sound and embedded metadata.").note()
          if pack.bytes > 15_000_000 {
            Text(
              "This may exceed email limits. Save to cloud storage and paste a sharing link below."
            ).foregroundStyle(.orange)
          }
        } else {
          Text("Imports a local copy into a new folder. Your desktop stays unchanged.").note()
        }
      } else if let recipe = item.recipe {
        Text(
          "Settings only · \(recipe.settings.formattedSpeed) · \(recipe.settings.formattedBrightness) brightness"
        )
        if !item.exported {
          Text(
            model.hasDraft
              ? "Replaces your current preview settings."
              : "Open a video first, then import this recipe."
          ).note()
        }
      }
      if item.exported {
        HStack {
          Button("Email file…") { email(item.source) }
          ShareLink(item: item.source) { Label("Share", systemImage: "square.and.arrow.up") }
          Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.source]) }
        }
        HStack {
          TextField("Paste a shared iCloud or Drive link", text: $link)
          Button("Email link…") { email(link) }.disabled(
            URL(string: link)?.scheme != "https" || URL(string: link)?.host == nil)
        }
        if mailError {
          Text("Mail is unavailable. Use Share or attach the saved file in your email app.").note()
        }
      }
      HStack {
        if model.transferring { ProgressView().controlSize(.small) }
        Spacer()
        Button(item.exported ? "Done" : "Cancel") { model.transfer = nil }.keyboardShortcut(
          .cancelAction)
        if !item.exported {
          Button("Import") { model.accept(item) }.keyboardShortcut(.defaultAction).disabled(
            item.recipe != nil && !model.hasDraft)
        }
      }.disabled(model.transferring)
    }.padding(24).frame(width: 475).interactiveDismissDisabled(model.transferring)
  }
}
