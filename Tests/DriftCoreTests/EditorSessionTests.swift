import DriftCore
import XCTest

final class EditorSessionTests: XCTestCase {
    private let a = URL(fileURLWithPath: "/tmp/a.mov")
    private let b = URL(fileURLWithPath: "/tmp/b.mp4")

    func testEmptySessionCannotApplyOrReset() {
        let session = EditorSession()
        XCTAssertFalse(session.canApply)
        XCTAssertFalse(session.canReset)
        XCTAssertFalse(session.isLive)
    }

    func testChoosingMediaCreatesUnappliedDraft() {
        var session = EditorSession()
        session.selectMedia(a)
        XCTAssertTrue(session.hasUnappliedChanges)
        XCTAssertTrue(session.canApply)
        XCTAssertNil(session.appliedMedia, "choosing media must not change the desktop")
    }

    func testPreviewEditsStaySeparateUntilApplied() {
        var session = EditorSession()
        session.selectMedia(a)
        session.markApplied(media: a, settings: session.draftSettings)
        XCTAssertFalse(session.hasUnappliedChanges)

        session.draftSettings.speed = 1.5
        session.draftSettings.scaling = .fit
        XCTAssertTrue(session.hasUnappliedChanges)
        XCTAssertEqual(session.appliedSettings, .default, "applied settings must not follow draft edits")
        XCTAssertTrue(session.draftDiffersOnlyInSettings)

        session.markApplied(media: a, settings: session.draftSettings)
        XCTAssertFalse(session.hasUnappliedChanges)
        XCTAssertEqual(session.appliedSettings?.speed, 1.5)
    }

    func testChangingFileIsUnapplied() {
        var session = EditorSession()
        session.markApplied(media: a, settings: .default)
        XCTAssertEqual(session.draftMedia, a, "an idle editor adopts the applied wallpaper")
        session.selectMedia(b)
        XCTAssertTrue(session.hasUnappliedChanges)
        XCTAssertFalse(session.draftDiffersOnlyInSettings)
    }

    func testResetRestoresDefaultsInDraftOnly() {
        var session = EditorSession()
        let custom = WallpaperSettings(speed: 0.5, brightness: 0.4, scaling: .fit)
        session.markApplied(media: a, settings: custom)
        XCTAssertTrue(session.canReset)
        session.resetAdjustments()
        XCTAssertEqual(session.draftSettings, .default)
        XCTAssertEqual(session.appliedSettings, custom)
        XCTAssertTrue(session.hasUnappliedChanges)
    }

    func testRevertReturnsToApplied() {
        var session = EditorSession()
        let custom = WallpaperSettings(speed: 0.5)
        session.markApplied(media: a, settings: custom)
        session.selectMedia(b)
        session.draftSettings.brightness = 0.3
        session.revertToApplied()
        XCTAssertEqual(session.draftMedia, a)
        XCTAssertEqual(session.draftSettings, custom)
        XCTAssertFalse(session.hasUnappliedChanges)
    }

    func testRemovingWallpaperKeepsDraftForReapply() {
        var session = EditorSession()
        session.markApplied(media: a, settings: .default)
        session.markApplied(media: nil, settings: nil)
        XCTAssertFalse(session.isLive)
        XCTAssertEqual(session.draftMedia, a)
        XCTAssertTrue(session.canApply)
    }

    func testSameFileIgnoresPathSpelling() {
        XCTAssertTrue(EditorSession.sameFile(URL(fileURLWithPath: "/tmp/x/../a.mov"), a))
    }
}
