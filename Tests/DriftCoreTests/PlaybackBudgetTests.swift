import XCTest
import DriftCore

final class PlaybackBudgetTests: XCTestCase {
    func testBlendPixelBudget() {
        for n in 0...200 {
            let (count, side) = PlaybackBudget.blendFrames(seconds: Double(n) / 100)
            XCTAssertTrue((2...40).contains(count))
            XCTAssertGreaterThan(side, 0)
            XCTAssertLessThanOrEqual(count * side * side * 4, 24 * 1024 * 1024)
        }
    }

    func testGrainUsesDirectPlayback() {
        var settings = WallpaperSettings.default
        settings.studio[.grain] = 0.45134765625
        settings.brightness = 0.84
        XCTAssertFalse(settings.studio.needsColorFilters)
        XCTAssertTrue(PlaybackBudget.canShare(settings, .default))
        settings.studio[.contrast] = 1.1
        XCTAssertTrue(settings.studio.needsColorFilters)
        XCTAssertFalse(PlaybackBudget.canShare(settings, .default))
        settings.studio[.contrast] = 1
        settings.speed = 1.5
        XCTAssertFalse(PlaybackBudget.canShare(settings, .default))
    }
}

extension PlaybackBudgetTests {
    func testDisplayAndBatteryCaps() {
        func policy(_ rate: Int, _ hz: Int, _ battery: Bool = false) -> RenderLimit {
            RenderLimit(requested: rate, refresh: hz, economical: battery, pixels: 3840)
        }
        XCTAssertEqual(policy(120, 60).fps, 60)
        XCTAssertEqual(policy(120, 120).fps, 120)
        XCTAssertEqual(policy(120, 144).fps, 120)
        XCTAssertEqual(policy(0, 120).fps, 60)
        XCTAssertEqual(policy(60, 50).fps, 50)
        XCTAssertEqual(policy(30, 60).fps, 30)
        XCTAssertEqual(policy(120, 120, true).fps, 24)
        XCTAssertEqual(policy(120, 120, true).longEdge, 1920)
        XCTAssertEqual(policy(120, 120).longEdge, 3840)
        XCTAssertEqual(policy(60, 60).mediaFPS(speed: 2), 30)
        XCTAssertEqual(policy(60, 60).mediaFPS(speed: 0.5), 120)
    }
}

extension PlaybackBudgetTests {
    func testIndependentOptOuts() {
        let fixed = RenderLimit(requested: 120, refresh: 120, economical: true, pixels: 3840, adaptiveFPS: false)
        XCTAssertEqual(fixed.fps, 120)
        XCTAssertEqual(fixed.longEdge, 1920)
        let full = RenderLimit(requested: 120, refresh: 60, economical: true, pixels: 3840,
                               adaptiveFPS: false, adaptiveResolution: false)
        XCTAssertEqual(full.fps, 60)
        XCTAssertEqual(full.longEdge, Int.max)
    }
}
