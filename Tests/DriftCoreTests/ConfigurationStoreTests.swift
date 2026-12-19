import DriftCore
import XCTest

final class ConfigurationStoreTests: XCTestCase {
    private var sandbox: TestSandbox!

    override func setUpWithError() throws { sandbox = try TestSandbox() }
    override func tearDown() { sandbox.cleanUp() }

    func testEmptyStoreLoadsNothing() {
        XCTAssertNil(ConfigurationStore(defaults: sandbox.defaults).load())
    }

    func testSaveLoadRoundTripAcrossInstances() throws {
        let file = try sandbox.writeFile("clip.mov")
        let settings = WallpaperSettings(speed: 0.75, brightness: 0.5, scaling: .fit)
        let record = try ConfigurationStore.makeStoredWallpaper(url: file, settings: settings, isPaused: true)
        try ConfigurationStore(defaults: sandbox.defaults).save(record)

        // A new instance on the same defaults simulates a relaunch.
        let loaded = try XCTUnwrap(ConfigurationStore(defaults: sandbox.defaults).load())
        XCTAssertEqual(loaded, record)
        XCTAssertEqual(loaded.settings, settings)
        XCTAssertTrue(loaded.isPaused)
        XCTAssertEqual(loaded.fileName, "clip.mov")
    }

    func testClearRemovesSavedWallpaper() throws {
        let store = ConfigurationStore(defaults: sandbox.defaults)
        let file = try sandbox.writeFile("clip.mp4")
        try store.save(ConfigurationStore.makeStoredWallpaper(url: file, settings: .default, isPaused: false))
        XCTAssertTrue(store.hasSavedWallpaper)
        store.clear()
        XCTAssertNil(store.load())
    }

    func testSetPausedPersists() throws {
        let store = ConfigurationStore(defaults: sandbox.defaults)
        let file = try sandbox.writeFile("clip.mp4")
        try store.save(ConfigurationStore.makeStoredWallpaper(url: file, settings: .default, isPaused: false))
        store.setPaused(true)
        XCTAssertEqual(ConfigurationStore(defaults: sandbox.defaults).load()?.isPaused, true)
    }

    func testSetPausedWithoutWallpaperDoesNothing() {
        let store = ConfigurationStore(defaults: sandbox.defaults)
        store.setPaused(true)
        XCTAssertNil(store.load())
    }

    func testCorruptDataIsIgnored() {
        sandbox.defaults.set(Data("{definitely not json".utf8), forKey: ConfigurationStore.defaultKey)
        XCTAssertNil(ConfigurationStore(defaults: sandbox.defaults).load())
        sandbox.defaults.set("a string, not data", forKey: ConfigurationStore.defaultKey)
        XCTAssertNil(ConfigurationStore(defaults: sandbox.defaults).load())
    }

    func testFutureSchemaIsIgnored() throws {
        let json = #"{"bookmark":"","path":"/x.mov","settings":{},"isPaused":false,"schema":99}"#
        sandbox.defaults.set(Data(json.utf8), forKey: ConfigurationStore.defaultKey)
        XCTAssertNil(ConfigurationStore(defaults: sandbox.defaults).load())
    }

    func testOutOfRangeStoredSettingsAreClamped() throws {
        let json = #"{"bookmark":"","path":"/x.mov","settings":{"speed":100,"brightness":0},"isPaused":false,"schema":1}"#
        sandbox.defaults.set(Data(json.utf8), forKey: ConfigurationStore.defaultKey)
        let loaded = try XCTUnwrap(ConfigurationStore(defaults: sandbox.defaults).load())
        XCTAssertEqual(loaded.settings.speed, 2.0)
        XCTAssertEqual(loaded.settings.brightness, 0.2, accuracy: 1e-9)
    }

    func testResolveFindsFile() throws {
        let file = try sandbox.writeFile("clip.mov")
        let record = try ConfigurationStore.makeStoredWallpaper(url: file, settings: .default, isPaused: false)
        let resolved = try ConfigurationStore.resolve(record).get()
        XCTAssertEqual(resolved.url.resolvingSymlinksInPath(), file.resolvingSymlinksInPath())
    }

    func testBookmarkFollowsMovedFile() throws {
        let file = try sandbox.writeFile("before.mov")
        let record = try ConfigurationStore.makeStoredWallpaper(url: file, settings: .default, isPaused: false)
        let moved = sandbox.url("after.mov")
        try FileManager.default.moveItem(at: file, to: moved)

        let resolved = try ConfigurationStore.resolve(record).get()
        XCTAssertEqual(resolved.url.lastPathComponent, "after.mov")
        XCTAssertNotNil(resolved.refreshedBookmark, "a moved file should yield a refreshed bookmark to save")
    }

    func testMissingFileReportsFileNotFound() throws {
        let file = try sandbox.writeFile("gone.mp4")
        let record = try ConfigurationStore.makeStoredWallpaper(url: file, settings: .default, isPaused: false)
        try FileManager.default.removeItem(at: file)

        switch ConfigurationStore.resolve(record) {
        case .success(let media): XCTFail("expected failure, resolved \(media.url)")
        case .failure(let error):
            XCTAssertEqual(error, .fileNotFound(fileName: "gone.mp4"))
            XCTAssertNotNil(error.recoverySuggestion)
        }
    }

    func testInvalidBookmarkFallsBackToPath() throws {
        let file = try sandbox.writeFile("clip.mov")
        let record = StoredWallpaper(bookmark: Data("garbage".utf8), path: file.path, settings: .default, isPaused: false)
        let resolved = try ConfigurationStore.resolve(record).get()
        XCTAssertEqual(resolved.url.path, file.path)
        XCTAssertNotNil(resolved.refreshedBookmark)
    }

    func testBookmarkForMissingFileFailsWithActionableError() {
        XCTAssertThrowsError(try ConfigurationStore.makeStoredWallpaper(
            url: sandbox.url("nope.mov"), settings: .default, isPaused: false)) { error in
            XCTAssertEqual(error as? MediaError, .accessNotSaved(fileName: "nope.mov"))
        }
    }
}
