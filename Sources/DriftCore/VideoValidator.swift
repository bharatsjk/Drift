import AVFoundation
import Foundation
import UniformTypeIdentifiers

/// Facts about a video that passed validation.
public struct VideoInfo: Equatable, Sendable {
    public let url: URL
    public let duration: Double
    /// Display size after applying the track's rotation.
    public let pixelSize: CGSize

    public init(url: URL, duration: Double, pixelSize: CGSize) {
        self.url = url
        self.duration = duration
        self.pixelSize = pixelSize
    }

    public var fileName: String { url.lastPathComponent }

    public var formattedDuration: String {
        let total = max(0, Int(duration.rounded()))
        let hours = total / 3600, minutes = (total % 3600) / 60, seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }

    public var formattedDimensions: String {
        "\(Int(pixelSize.width.rounded())) × \(Int(pixelSize.height.rounded()))"
    }
}

/// Checks that a local file is a playable MP4/MOV with a decodable video track.
/// All AVFoundation work is asynchronous so the UI never blocks.
public enum VideoValidator {
    public static let supportedContentTypes: [UTType] = [.mpeg4Movie, .quickTimeMovie]

    public static func isSupportedType(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "mp4" || ext == "mov" { return true }
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return supportedContentTypes.contains { type.conforms(to: $0) }
    }

    /// Cheap synchronous checks: URL kind, extension, existence and readability.
    public static func checkFile(_ url: URL) throws {
        guard url.isFileURL else { throw MediaError.notAFileURL }
        let name = url.lastPathComponent
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw MediaError.fileNotFound(fileName: name)
        }
        if isDirectory.boolValue { throw MediaError.isDirectory(fileName: name) }
        guard isSupportedType(url) else {
            throw MediaError.unsupportedType(fileExtension: url.pathExtension.lowercased())
        }
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw MediaError.unreadable(fileName: name)
        }
    }

    /// Full validation: loads the asset asynchronously and inspects its video track.
    public static func validate(_ url: URL) async throws -> VideoInfo {
        try checkFile(url)
        let name = url.lastPathComponent
        let asset = AVURLAsset(url: url)

        let isPlayable: Bool
        let duration: CMTime
        do {
            (isPlayable, duration) = try await asset.load(.isPlayable, .duration)
        } catch {
            throw MediaError.notPlayable(fileName: name)
        }
        guard isPlayable else { throw MediaError.notPlayable(fileName: name) }

        let tracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        guard let track = tracks.first else { throw MediaError.noVideoTrack(fileName: name) }

        let naturalSize: CGSize
        let transform: CGAffineTransform
        let isDecodable: Bool
        do {
            (naturalSize, transform, isDecodable) = try await track.load(.naturalSize, .preferredTransform, .isDecodable)
        } catch {
            throw MediaError.notPlayable(fileName: name)
        }
        guard isDecodable else { throw MediaError.unsupportedCodec(fileName: name) }

        let seconds = duration.seconds
        guard seconds.isFinite, seconds > 0 else { throw MediaError.emptyDuration(fileName: name) }

        let oriented = CGRect(origin: .zero, size: naturalSize).applying(transform)
        let size = CGSize(width: abs(oriented.width), height: abs(oriented.height))
        guard size.width > 0, size.height > 0 else { throw MediaError.noVideoTrack(fileName: name) }

        return VideoInfo(url: url, duration: seconds, pixelSize: size)
    }
}
