import DriftCore
import SwiftUI

private let tones: [Color] = [.orange, .pink, .purple, .blue, .mint, .yellow]
private func tone(_ album: Album) -> Color {
  tones.indices.contains(album.accent) ? tones[album.accent] : .orange
}

struct CollectionView: View {
  @Bindable var model: SettingsModel
  @Environment(\.dismiss) var dismiss
  @AppStorage("rotation") private var rotation = 0
  @State private var filter = "All"
  @State private var query = ""
  @State private var sorting = "Library order"
  @State private var editing: Album?
  @State private var deleting = false
  @State private var targeted = false
  private var folder: Album? { model.albums.first { $0.id == model.selectedAlbum } }
  private var list: [Clip] { model.members(folder?.id) }
  private var visible: [Clip] {
    let result = list.filter { clip in
      (filter != "Favorites" || clip.favorite == true)
        && (filter != "Recent" || clip.lastUsed != nil)
        && (query.isEmpty || clip.url.lastPathComponent.localizedCaseInsensitiveContains(query))
    }
    if filter == "Recent" || sorting == "Last played" {
      return result.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
    }
    if sorting == "Name" {
      return result.sorted {
        $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent)
          == .orderedAscending
      }
    }
    return result
  }

  private func select(_ id: UUID?) {
    model.selectedAlbum = id
    query = ""
    filter = "All"
    model.libraryMessage = ""
  }

  private func rotate() {
    let ids = Set(list.map(\.url))
    model.clips = model.clips.map { original in
      var clip = original
      clip.queued = ids.contains(clip.url)
      return clip
    }
    if rotation == 0 { rotation = 300 }
    model.scheduleRotation(reset: true)
    if let first = list.first(where: { FileManager.default.fileExists(atPath: $0.url.path) }) {
      model.quickApply(first)
    }
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Library").font(.system(size: 30, design: .serif)).italic()
      Button {
        select(nil)
      } label: {
        Label("All videos", systemImage: "rectangle.stack").frame(
          maxWidth: .infinity, alignment: .leading
        )
        .padding(9).background(
          folder == nil ? model.accent.opacity(0.15) : .clear,
          in: RoundedRectangle(cornerRadius: 10))
      }.buttonStyle(.plain)
      HStack {
        Text("FOLDERS").tracking(1.5).font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button {
          editing = Album("")
        } label: {
          Image(systemName: "folder.badge.plus")
        }.buttonStyle(.plain).help("New folder")
      }
      ScrollView {
        LazyVStack(spacing: 10) {
          ForEach(model.albums.filter(\.favorite) + model.albums.filter { !$0.favorite }) { album in
            let files = model.members(album.id)
            Button {
              select(album.id)
            } label: {
              HStack {
                ZStack {
                  RoundedRectangle(cornerRadius: 6).fill(tone(album)).frame(width: 42, height: 28)
                    .rotationEffect(.degrees(-9)).offset(y: -3)
                  if let url = album.cover ?? files.first?.url {
                    ClipPoster(url: url).scaleEffect(0.5).frame(width: 45, height: 27)
                  } else {
                    Image(systemName: "folder.fill").foregroundStyle(.black)
                  }
                }
                VStack(alignment: .leading) {
                  Text(album.name).lineLimit(1)
                  Text("\(files.count) clips").foregroundStyle(.secondary).font(.caption)
                }
                Spacer(minLength: 0)
                if album.favorite {
                  Image(systemName: "heart.fill").foregroundStyle(tone(album)).font(.caption)
                }
              }.padding(8).background(
                folder?.id == album.id ? tone(album).opacity(0.16) : .clear,
                in: RoundedRectangle(cornerRadius: 10)
              ).contentShape(Rectangle())
            }.buttonStyle(.plain).dropDestination(for: URL.self) { urls, _ in
              select(album.id)
              model.addFiles(urls, to: album.id)
              return true
            }
          }
        }.padding(.top, 5)
      }
      Button("New folder…") { editing = Album("") }.keyboardShortcut("n")
    }.padding(16).frame(width: 202).background(.black.opacity(0.23))
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(folder?.name ?? "All videos").font(.title2.weight(.medium)).lineLimit(1)
        Spacer()
        Button("Import…") { model.chooseFiles() }
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      if let folder {
        HStack {
          Button("Edit") { editing = folder }
          Button {
            if let i = model.albums.firstIndex(where: { $0.id == folder.id }) {
              model.albums[i].favorite.toggle()
            }
          } label: {
            Image(systemName: folder.favorite ? "heart.fill" : "heart")
          }.help("Favorite folder")
          Button("Play folder") { rotate() }.disabled(
            list.isEmpty || model.isApplying || model.session.hasUnappliedChanges
          ).help("Replace the playlist and start playback. Apply or revert edits first.")
          Button("Share pack…") { model.export(folder, list, as: "driftpack") }.disabled(
            list.isEmpty)
          Spacer()
          Button {
            deleting = true
          } label: {
            Image(systemName: "trash")
          }.help("Delete folder")
        }
      }
      HStack {
        TextField("Search videos", text: $query).textFieldStyle(.roundedBorder)
        Menu(sorting) {
          ForEach(["Library order", "Name", "Last played"], id: \.self) { order in
            Button(order) { sorting = order }
          }
        }.fixedSize()
      }
      Picker("Show", selection: $filter) {
        ForEach(["All", "Recent", "Favorites", "Playlist"], id: \.self) { Text($0).tag($0) }
      }.labelsHidden().pickerStyle(.segmented)
    }
  }

  @ViewBuilder private func row(_ clip: Clip) -> some View {
    let missing = !FileManager.default.fileExists(atPath: clip.url.path)
    HStack {
      Button {
        if let i = model.clips.firstIndex(where: { $0.url == clip.url }) {
          model.clips[i].queued.toggle()
        }
      } label: {
        Image(systemName: clip.queued ? "checkmark.circle.fill" : "circle").foregroundStyle(
          clip.queued ? model.accent : .secondary)
      }.help("Toggle playlist")
      Button {
        dismiss()
        if missing { model.relink(clip) } else { model.load(clip.url) }
      } label: {
        HStack {
          ClipPoster(url: clip.url)
          VStack(alignment: .leading) {
            Text(clip.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
            if missing {
              Text("Locate video…").foregroundStyle(.orange)
            } else {
              Text(
                "\(clip.settings.formattedSpeed)  ·  \(clip.settings.formattedBrightness) brightness"
              ).font(.caption).foregroundStyle(.secondary)
            }
          }
          Spacer(minLength: 0)
        }.contentShape(Rectangle())
      }.help(clip.url.path).draggable(clip.url)
      Button {
        model.heart(clip.url)
      } label: {
        Image(systemName: clip.favorite == true ? "heart.fill" : "heart").foregroundStyle(
          model.accent)
      }.help("Toggle favorite")
      Menu {
        if let folder {
          Button("Use as cover") {
            if let i = model.albums.firstIndex(where: { $0.id == folder.id }) {
              model.albums[i].cover = clip.url
            }
          }
          Button("Remove from folder") { model.membership(clip.url, folder.id, add: false) }
        }
        Menu("Folders") {
          ForEach(model.albums) { album in
            let member = clip.folders?.contains(album.id) == true
            Button((member ? "✓ " : "") + album.name) {
              model.membership(clip.url, album.id, add: !member)
            }
          }
        }.disabled(model.albums.isEmpty)
        Divider()
        if model.session.draftMedia == clip.url && model.draftSettings != clip.settings {
          Button("Save current edits to library") {
            model.remember(clip.url, model.draftSettings)
            model.libraryMessage = "Edits saved for sharing."
          }
        }
        Button("Share wallpaper…") {
          model.export(
            Album(clip.url.deletingPathExtension().lastPathComponent), [clip], as: "driftwall")
        }.disabled(missing)
        Button("Share settings only…") { model.export(Album("Recipe"), [clip], as: "driftrecipe") }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([clip.url]) }
          .disabled(missing)
        Divider()
        Button("Forget from library", role: .destructive) { model.forget(clip) }
      } label: {
        Image(systemName: "ellipsis.circle")
      }.menuStyle(.borderlessButton).fixedSize()
    }.buttonStyle(.plain)
  }

  var body: some View {
    HStack(spacing: 0) {
      sidebar
      Divider()
      VStack(alignment: .leading, spacing: 14) {
        header
        if model.transferring { ProgressView("Working…").controlSize(.small) }
        if !model.libraryMessage.isEmpty {
          Text(model.libraryMessage).font(.callout).foregroundStyle(model.accent).lineLimit(3)
        }
        ScrollView {
          let rows = visible.filter { filter != "Playlist" || $0.queued }
          if rows.isEmpty {
            ContentUnavailableView(
              "No videos here", systemImage: "film",
              description: Text("Drop MP4 or MOV files here, or import a Drift pack."))
          }
          LazyVStack(spacing: 9) {
            ForEach(rows) { clip in
              row(clip)
              Divider()
            }
          }
        }
        HStack {
          Picker("Change every", selection: $rotation) {
            Text("Off").tag(0)
            Text("30 seconds").tag(30)
            Text("5 minutes").tag(300)
            Text("30 minutes").tag(1800)
            Text("1 hour").tag(3600)
          }.fixedSize().onChange(of: rotation) { model.scheduleRotation(reset: true) }
          Spacer()
          Text("\(model.clips.filter(\.queued).count) queued").foregroundStyle(.secondary)
        }
        Text("Drag clips to folders. Check clips to rotate. Editing or pausing stops rotation.")
          .font(.caption).foregroundStyle(.secondary)
      }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(targeted ? model.accent.opacity(0.12) : .clear)
        .dropDestination(for: URL.self) { urls, _ in
          model.addFiles(urls, to: model.selectedAlbum)
          return true
        } isTargeted: {
          targeted = $0
        }
    }.frame(width: 720, height: 490).tint(model.accent)
      .onChange(of: model.selectedAlbum) {
        query = ""
        filter = "All"
      }
      .disabled(model.transferring).interactiveDismissDisabled(model.transferring)
      .sheet(item: $model.transfer) { item in TransferView(item: item, model: model) }
      .sheet(item: $editing) { album in FolderEditor(model: model, album: album) }
      .alert("Delete this folder?", isPresented: $deleting) {
        Button("Cancel", role: .cancel) {}
        Button("Delete", role: .destructive) {
          if let id = model.selectedAlbum {
            model.clips = model.clips.map { value in
              var c = value
              c.folders?.remove(id)
              return c
            }
            model.albums.removeAll { $0.id == id }
            select(nil)
          }
        }
      } message: {
        Text("Videos stay in All videos and on disk.")
      }
  }
}

private struct FolderEditor: View {
  let model: SettingsModel
  @State var album: Album
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Collection details").font(.title2)
      TextField("Folder name", text: $album.name)
      TextField("Creator (optional)", text: $album.creator)
      TextField("Description (optional)", text: $album.summary, axis: .vertical).lineLimit(2...4)
      HStack {
        ForEach(tones.indices, id: \.self) { i in
          Button {
            album.accent = i
          } label: {
            Circle().fill(tones[i]).frame(width: 24, height: 24).overlay {
              if album.accent == i { Image(systemName: "checkmark").foregroundStyle(.black) }
            }
          }.buttonStyle(.plain).accessibilityLabel(
            ["Orange", "Pink", "Purple", "Blue", "Mint", "Yellow"][i])
        }
      }
      Text("Use a video’s ••• menu to set the cover.").note()
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          album.name = album.name.trimmingCharacters(in: .whitespacesAndNewlines)
          if let i = model.albums.firstIndex(where: { $0.id == album.id }) {
            model.albums[i] = album
          } else {
            model.albums.append(album)
          }
          model.selectedAlbum = album.id
          dismiss()
        }.keyboardShortcut(.defaultAction).disabled(
          album.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || album.name.count > 100 || album.creator.count > 100 || album.summary.count > 1000)
      }
    }.padding(24).frame(width: 380)
  }
}
