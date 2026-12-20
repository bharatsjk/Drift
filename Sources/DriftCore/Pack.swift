import Foundation

public struct Album: Identifiable, Codable, Sendable {
  public var id = UUID()
  public var name: String
  public var creator = ""
  public var summary = ""
  public var accent = 0
  public var favorite = false
  public var cover: URL?
  public init(_ name: String) { self.name = name }
}

public struct DriftPack: Codable, Sendable {
  public struct Entry: Codable, Sendable {
    public let name: String
    public let size: UInt64
    public let settings: WallpaperSettings
    public let thumbnail: Data?
  }
  public let version: Int
  public let title: String
  public let creator: String
  public let summary: String
  public let accent: Int
  public let cover: Int
  public let entries: [Entry]
  public var bytes: UInt64 { entries.reduce(0) { $0 + $1.size } }
  private static let magic = Data("DRIFTP01".utf8)
  private static let maxHeader = 16 * 1024 * 1024
  private static var invalid: CocoaError { CocoaError(.fileReadCorruptFile) }

  public init(album: Album, clips: [Clip], thumbnails: [Data?] = []) throws {
    version = 1
    title = album.name
    creator = album.creator
    summary = album.summary
    accent = album.accent
    cover = clips.firstIndex { $0.url == album.cover } ?? 0
    entries = try clips.enumerated().map { i, clip in
      try VideoValidator.checkFile(clip.url)
      let info = try clip.url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
      guard info.isRegularFile == true, let size = info.fileSize, size > 0 else {
        throw Self.invalid
      }
      return Entry(
        name: clip.url.lastPathComponent, size: UInt64(size), settings: clip.settings,
        thumbnail: thumbnails.indices.contains(i) ? thumbnails[i] : nil)
    }
    try validate()
  }

  private func validate() throws {
    guard version == 1, (1...500).contains(entries.count), entries.indices.contains(cover),
      (0...5).contains(accent), (1...100).contains(title.count),
      creator.count <= 100, summary.count <= 1000
    else { throw Self.invalid }
    for e in entries {
      guard e.size > 0, e.size <= 1 << 40, (e.thumbnail?.count ?? 0) <= 100_000,
        e.name.utf8.count <= 255, !e.name.hasPrefix("."),
        e.name.rangeOfCharacter(from: .controlCharacters) == nil,
        !e.name.contains("/"), !e.name.contains("\\"), !e.name.contains(":"),
        ["mp4", "mov"].contains((e.name as NSString).pathExtension.lowercased())
      else { throw Self.invalid }
    }
  }

  private static func transfer(_ input: FileHandle, _ output: FileHandle, count: UInt64) throws {
    var left = count
    while left > 0 {
      try Task.checkCancellation()
      try autoreleasepool {
        guard let data = try input.read(upToCount: Int(min(left, 1_048_576))), !data.isEmpty else {
          throw invalid
        }
        try output.write(contentsOf: data)
        left -= UInt64(data.count)
      }
    }
  }

  // A bounded JSON header followed by the original media, without local paths.
  public func write(_ clips: [Clip], to url: URL) throws {
    guard clips.count == entries.count, url.isFileURL else { throw Self.invalid }
    let header = try JSONEncoder().encode(self)
    guard header.count <= Self.maxHeader else { throw CocoaError(.fileWriteOutOfSpace) }
    let temp = url.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    try Self.magic.write(to: temp, options: .withoutOverwriting)
    let output = try FileHandle(forWritingTo: temp)
    defer { try? output.close() }
    try output.seekToEnd()
    var n = UInt32(header.count).bigEndian
    try output.write(contentsOf: withUnsafeBytes(of: &n) { Data($0) })
    try output.write(contentsOf: header)
    for (clip, entry) in zip(clips, entries) {
      let input = try FileHandle(forReadingFrom: clip.url)
      defer { try? input.close() }
      guard try input.seekToEnd() == entry.size else { throw Self.invalid }
      try input.seek(toOffset: 0)
      try Self.transfer(input, output, count: entry.size)
    }
    try output.close()
    if FileManager.default.fileExists(atPath: url.path) {
      _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
    } else {
      try FileManager.default.moveItem(at: temp, to: url)
    }
  }

  public static func inspect(_ url: URL) throws -> DriftPack {
    guard url.isFileURL else { throw invalid }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    return try readHeader(handle)
  }

  private static func readHeader(_ handle: FileHandle) throws -> DriftPack {
    let size = try handle.seekToEnd()
    try handle.seek(toOffset: 0)
    guard try handle.read(upToCount: 8) == magic, let length = try handle.read(upToCount: 4),
      length.count == 4
    else { throw invalid }
    let n = length.reduce(0) { $0 * 256 + Int($1) }
    guard n <= maxHeader, let data = try handle.read(upToCount: n), data.count == n else {
      throw invalid
    }
    let pack = try JSONDecoder().decode(Self.self, from: data)
    try pack.validate()
    guard size == UInt64(n + 12) + pack.bytes else { throw invalid }
    return pack
  }

  public func unpack(
    _ url: URL, into root: URL,
    verify: (URL) async throws -> Void
  ) async throws -> (Album, [Clip]) {
    guard url.isFileURL, root.isFileURL else { throw Self.invalid }
    let input = try FileHandle(forReadingFrom: url)
    defer { try? input.close() }
    let actual = try Self.readHeader(input)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    guard try encoder.encode(actual) == encoder.encode(self) else { throw Self.invalid }
    let fm = FileManager.default
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    let dir = root.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: false)
    var success = false
    defer { if !success { try? fm.removeItem(at: dir) } }
    var album = Album(title)
    album.creator = creator
    album.summary = summary
    album.accent = accent
    var clips = [Clip]()
    for (index, entry) in entries.enumerated() {
      let folder = dir.appendingPathComponent(String(index))
      try fm.createDirectory(at: folder, withIntermediateDirectories: false)
      let file = folder.appendingPathComponent(entry.name)
      try Data().write(to: file, options: .withoutOverwriting)
      let output = try FileHandle(forWritingTo: file)
      defer { try? output.close() }
      try Self.transfer(input, output, count: entry.size)
      try output.close()
      try await verify(file)
      var clip = Clip(url: file, settings: entry.settings)
      clip.folders = [album.id]
      clips.append(clip)
    }
    album.cover = clips[cover].url
    success = true
    return (album, clips)
  }
}
