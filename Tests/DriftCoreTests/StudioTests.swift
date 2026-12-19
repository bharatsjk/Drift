import XCTest

@testable import DriftCore

final class StudioTests: XCTestCase {
  func testLegacy() throws {
    let old = Data(#"{"speed":1.25,"scaling":"fit","brightness":0.75}"#.utf8)
    let x = try JSONDecoder().decode(WallpaperSettings.self, from: old)
    XCTAssertEqual(x.studio, Studio())
    XCTAssertEqual(x.speed, 1.25)
    XCTAssertEqual(x.scaling, .fit)
  }
  func testBounds() throws {
    let data = Data(#"{"start":0.8,"end":0.1,"zoom":800,"contrast":-4}"#.utf8)
    let s = try JSONDecoder().decode(Studio.self, from: data)
    XCTAssertEqual(s[.zoom], 3)
    XCTAssertEqual(s[.contrast], 0)
    XCTAssertEqual(s[.start], 0)
    XCTAssertEqual(s[.end], 1)
  }
  func testBlend() {
    var s = Studio()
    s[.start] = 0.25
    s[.end] = 0.75
    s[.blend] = 2
    let r = s.loop(4)
    XCTAssertEqual(r.from, 1)
    XCTAssertEqual(r.to, 3)
    XCTAssertEqual(r.fade, 0.9, accuracy: 0.001)
    XCTAssertLessThan(s.loop(0.1).fade, 0.05)
  }
  func testRoundTrip() throws {
    var x = WallpaperSettings()
    for d in Dial.allCases { x.studio[d] = d == .end ? 1 : 0.33 }
    let bytes = try JSONEncoder().encode(x)
    XCTAssertEqual(try JSONDecoder().decode(WallpaperSettings.self, from: bytes), x)
  }
  func testRevert() {
    var session = EditorSession()
    session.markApplied(media: URL(fileURLWithPath: "/sample.mov"), settings: .default)
    session.draftSettings.studio[.grain] = 0.2
    XCTAssertTrue(session.canApply)
    session.revertToApplied()
    XCTAssertFalse(session.canApply)
  }
}
