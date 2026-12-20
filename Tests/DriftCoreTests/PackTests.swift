import DriftCore
import XCTest

final class PackTests: XCTestCase {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  var file: URL { root.appendingPathComponent("test.driftpack") }
  var output: URL { root.appendingPathComponent("Imported") }
  override func setUpWithError() throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  }
  override func tearDown() { try? FileManager.default.removeItem(at: root) }

  func fixture() throws -> [Clip] {
    var album = Album("Space")
    album.creator = "Test"
    album.summary = "Waves"
    album.accent = 3
    let list = try (0...1).map { i in
      let dir = root.appendingPathComponent(String(i))
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      let url = dir.appendingPathComponent("sky.mp4")
      try Data(repeating: UInt8(i + 1), count: 1_048_593).write(to: url)
      var clip = Clip(url: url, settings: .default)
      clip.settings.studio[.zoom] = 2
      clip.settings.studio[.clock] = 1
      clip.favorite = true
      clip.queued = true
      return clip
    }
    album.cover = list.last!.url
    try DriftPack(album: album, clips: list).write(list, to: file)
    return list
  }

  func testRoundTripWithSameNamedFiles() async throws {
    let list = try fixture()
    let archive = try DriftPack.inspect(file)
    XCTAssertEqual(archive.bytes, 2_097_186)
    XCTAssertNil(try Data(contentsOf: file).range(of: Data(root.path.utf8)))
    let (folder, clips) = try await archive.unpack(file, into: output) { _ in }
    XCTAssertEqual(folder.cover, clips[1].url)
    XCTAssertEqual(folder.name, "Space")
    XCTAssertEqual(folder.creator, "Test")
    XCTAssertEqual(folder.summary, "Waves")
    XCTAssertEqual(folder.accent, 3)
    XCTAssertNotEqual(clips[0].url, clips[1].url)
    for (original, copy) in zip(list, clips) {
      XCTAssertEqual(try Data(contentsOf: copy.url), try Data(contentsOf: original.url))
      XCTAssertEqual(original.settings, copy.settings)
      XCTAssertEqual(copy.folders, [folder.id])
      XCTAssertFalse(copy.queued)
      XCTAssertNil(copy.favorite)
    }
  }

  func testPartialImportRemoved() async throws {
    _ = try fixture()
    let pack = try DriftPack.inspect(file)
    do {
      _ = try await pack.unpack(file, into: output) { url in
        if url.deletingLastPathComponent().lastPathComponent == "1" {
          throw CocoaError(.fileReadCorruptFile)
        }
      }
      XCTFail("Expected failure")
    } catch { XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: output.path), []) }
  }

  func testTruncatedOrExtraBytesRejected() throws {
    _ = try fixture()
    let original = try Data(contentsOf: file)
    for data in [original.dropLast(), original + Data([0]), Data("bad".utf8)] {
      try data.write(to: file)
      XCTAssertThrowsError(try DriftPack.inspect(file))
    }
  }

  func testPathEscapesRejected() throws {
    _ = try fixture()
    var data = try Data(contentsOf: file)
    let range = try XCTUnwrap(data.range(of: Data("sky.mp4".utf8)))
    data.replaceSubrange(range, with: Data("../.mp4".utf8))
    try data.write(to: file)
    XCTAssertThrowsError(try DriftPack.inspect(file))
  }

  func testFailedExportPreservesPreviousFile() throws {
    let clips = try fixture()
    let pack = try DriftPack.inspect(file)
    try FileManager.default.removeItem(at: clips[1].url)
    XCTAssertThrowsError(try pack.write(clips, to: file))
    XCTAssertEqual(try DriftPack.inspect(file).entries.count, 2)
  }
}
