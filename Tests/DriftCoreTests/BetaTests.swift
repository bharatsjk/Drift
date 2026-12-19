import DriftCore
import XCTest

final class BetaTests: XCTestCase {
    func testLegacyLibraryAndFavorites() throws {
        let old = Data(#"{"url":"file:///tmp/a.mov","settings":{},"queued":true}"#.utf8)
        var clip = try JSONDecoder().decode(Clip.self, from: old)
        XCTAssertTrue(clip.queued)
        XCTAssertNil(clip.favorite)
        clip.favorite = true
        clip.lastUsed = Date(timeIntervalSince1970: 42)
        clip.url = URL(fileURLWithPath: "/tmp/moved.mov")
        let result = try JSONDecoder().decode(Clip.self, from: JSONEncoder().encode(clip))
        XCTAssertEqual(result.lastUsed, clip.lastUsed)
        XCTAssertTrue(result.favorite == true && result.queued)
    }
    func testStableOutranksBetaAndDraftIsIgnored() throws {
        let data = Data(#"[{"tag_name":"v1.0.0-beta.10","draft":false,"assets":[]},{"tag_name":"v1.0.0","draft":false,"assets":[{"name":"Drift-v1.0.0-macOS-arm64.zip"}]},{"tag_name":"v2.0.0","draft":true,"assets":[]}]"#.utf8)
        let update = try XCTUnwrap(Release.newest(data))
        XCTAssertEqual(update.tag_name, "v1.0.0")
        XCTAssertEqual(update.destination.absoluteString,"https://github.com/bharatsjk/Drift/releases/download/v1.0.0/Drift-v1.0.0-macOS-arm64.zip")
        XCTAssertNil(Release.rank("v1.2.3/other"))
    }
    func testNoDowngrade() throws {
        let data = Data(#"[{"tag_name":"v1.0.0-beta.2","draft":false,"assets":[]},{"tag_name":"BETAS","draft":false,"assets":[]}]"#.utf8)
        XCTAssertNil(try Release.newest(data))
    }
    func testModesPreservePausePreference() throws {
        let id = UUID().uuidString
        let d = try XCTUnwrap(UserDefaults(suiteName:id))
        defer { d.removePersistentDomain(forName:id) }
        d.set(true, forKey: "saveBattery")
        Mode.eco.install(in:d)
        XCTAssertTrue(d.bool(forKey:"alwaysEco"))
        XCTAssertEqual(d.integer(forKey:"fpsLimit"),24)
        Mode.performance.install(in:d)
        XCTAssertFalse(d.bool(forKey:"adaptiveFPS"))
        XCTAssertEqual(d.integer(forKey:"fpsLimit"),120)
        Mode.balanced.install(in:d)
        XCTAssertTrue(d.bool(forKey:"adaptiveResolution"))
        XCTAssertFalse(d.bool(forKey:"alwaysEco"))
        XCTAssertTrue(d.bool(forKey:"saveBattery"))
    }
}
