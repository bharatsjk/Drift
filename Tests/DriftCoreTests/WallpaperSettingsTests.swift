import DriftCore
import XCTest

final class WallpaperSettingsTests: XCTestCase {
    func testDefaults() {
        let settings = WallpaperSettings.default
        XCTAssertEqual(settings.speed, 1.0)
        XCTAssertEqual(settings.brightness, 1.0)
        XCTAssertEqual(settings.scaling, .fill)
        XCTAssertEqual(settings.dimmingOpacity, 0, accuracy: 1e-9)
    }

    func testSpeedIsClampedToRange() {
        XCTAssertEqual(WallpaperSettings(speed: 0.01).speed, 0.25)
        XCTAssertEqual(WallpaperSettings(speed: 9).speed, 2.0)
        XCTAssertEqual(WallpaperSettings(speed: -3).speed, 0.25)
        var settings = WallpaperSettings()
        settings.speed = 5
        XCTAssertEqual(settings.speed, 2.0)
        settings.speed = 0.1
        XCTAssertEqual(settings.speed, 0.25)
    }

    func testSpeedSnapsToSteps() {
        XCTAssertEqual(WallpaperSettings(speed: 1.337).speed, 1.35, accuracy: 1e-9)
        XCTAssertEqual(WallpaperSettings(speed: 0.26).speed, 0.25, accuracy: 1e-9)
    }

    func testBrightnessIsClampedAndDrivesDimming() {
        XCTAssertEqual(WallpaperSettings(brightness: 0).brightness, 0.2, accuracy: 1e-9)
        XCTAssertEqual(WallpaperSettings(brightness: 3).brightness, 1.0, accuracy: 1e-9)
        XCTAssertEqual(WallpaperSettings(brightness: 0.75).dimmingOpacity, 0.25, accuracy: 1e-9)
    }

    func testNonFiniteValuesFallBackToDefaults() {
        let settings = WallpaperSettings(speed: .nan, brightness: .infinity)
        XCTAssertEqual(settings.speed, 1.0)
        XCTAssertEqual(settings.brightness, 1.0)
    }

    func testCodableRoundTrip() throws {
        let original = WallpaperSettings(speed: 0.5, brightness: 0.6, scaling: .fit)
        let decoded = try JSONDecoder().decode(WallpaperSettings.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(decoded, original)
    }

    func testDecodingClampsOutOfRangeAndToleratesMissingOrInvalidKeys() throws {
        let json = Data(#"{"speed": 40, "brightness": -1, "scaling": "stretch"}"#.utf8)
        let decoded = try JSONDecoder().decode(WallpaperSettings.self, from: json)
        XCTAssertEqual(decoded.speed, 2.0)
        XCTAssertEqual(decoded.brightness, 0.2, accuracy: 1e-9)
        XCTAssertEqual(decoded.scaling, .fill)

        let empty = try JSONDecoder().decode(WallpaperSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, .default)
    }

    func testFormatting() {
        XCTAssertEqual(WallpaperSettings(speed: 1).formattedSpeed, "1×")
        XCTAssertEqual(WallpaperSettings(speed: 0.25).formattedSpeed, "0.25×")
        XCTAssertEqual(WallpaperSettings(speed: 1.5).formattedSpeed, "1.5×")
        XCTAssertEqual(WallpaperSettings(brightness: 0.85).formattedBrightness, "85%")
    }
}
