import DriftCore
import XCTest

final class VideoValidatorTests: XCTestCase {
    private var sandbox: TestSandbox!

    override func setUpWithError() throws { sandbox = try TestSandbox() }
    override func tearDown() { sandbox.cleanUp() }

    private func assertValidationFails(_ url: URL, with expected: MediaError,
                                       file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await VideoValidator.validate(url)
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? MediaError, expected, file: file, line: line)
            XCTAssertNotNil((error as? MediaError)?.recoverySuggestion, file: file, line: line)
        }
    }

    func testSupportedTypes() {
        XCTAssertTrue(VideoValidator.isSupportedType(URL(fileURLWithPath: "/a.mp4")))
        XCTAssertTrue(VideoValidator.isSupportedType(URL(fileURLWithPath: "/a.MOV")))
        XCTAssertFalse(VideoValidator.isSupportedType(URL(fileURLWithPath: "/a.gif")))
        XCTAssertFalse(VideoValidator.isSupportedType(URL(fileURLWithPath: "/a.txt")))
        XCTAssertFalse(VideoValidator.isSupportedType(URL(fileURLWithPath: "/noextension")))
    }

    func testRejectsRemoteURL() async {
        await assertValidationFails(URL(string: "https://example.com/a.mp4")!, with: .notAFileURL)
    }

    func testRejectsMissingFile() async {
        await assertValidationFails(sandbox.url("missing.mov"), with: .fileNotFound(fileName: "missing.mov"))
    }

    func testRejectsUnsupportedExtension() async throws {
        let url = try sandbox.writeFile("notes.txt")
        await assertValidationFails(url, with: .unsupportedType(fileExtension: "txt"))
        let gif = try sandbox.writeFile("anim.gif")
        await assertValidationFails(gif, with: .unsupportedType(fileExtension: "gif"))
    }

    func testRejectsDirectoryNamedLikeAVideo() async throws {
        let dir = sandbox.url("folder.mov")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        await assertValidationFails(dir, with: .isDirectory(fileName: "folder.mov"))
    }

    func testRejectsGarbageWithVideoExtension() async throws {
        let url = try sandbox.writeFile("fake.mp4", contents: Data((0..<4096).map { UInt8($0 % 251) }))
        await assertValidationFails(url, with: .notPlayable(fileName: "fake.mp4"))
    }

    func testRejectsEmptyFile() async throws {
        let url = try sandbox.writeFile("empty.mov", contents: Data())
        await assertValidationFails(url, with: .notPlayable(fileName: "empty.mov"))
    }

    func testRejectsUnreadableFile() async throws {
        let url = try sandbox.writeFile("locked.mov")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path) }
        await assertValidationFails(url, with: .unreadable(fileName: "locked.mov"))
    }

    func testAcceptsRealMP4() async throws {
        let url = try await sandbox.makeVideo("real.mp4", width: 64, height: 48, frames: 6)
        let info = try await VideoValidator.validate(url)
        XCTAssertEqual(info.fileName, "real.mp4")
        XCTAssertEqual(info.pixelSize, CGSize(width: 64, height: 48))
        XCTAssertGreaterThan(info.duration, 0)
        XCTAssertEqual(info.formattedDimensions, "64 × 48")
        XCTAssertEqual(info.formattedDuration, "0:01")
    }

    func testAcceptsRealMOV() async throws {
        let url = try await sandbox.makeVideo("real.mov")
        let info = try await VideoValidator.validate(url)
        XCTAssertGreaterThan(info.duration, 0)
    }

    func testDurationFormatting() {
        let url = URL(fileURLWithPath: "/a.mov")
        XCTAssertEqual(VideoInfo(url: url, duration: 12.4, pixelSize: .zero).formattedDuration, "0:12")
        XCTAssertEqual(VideoInfo(url: url, duration: 3725, pixelSize: .zero).formattedDuration, "1:02:05")
    }
}
