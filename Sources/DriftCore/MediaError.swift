import Foundation

/// Every way a chosen or saved video can be unusable, each with an actionable explanation.
public enum MediaError: Error, Equatable, Sendable, LocalizedError {
    case notAFileURL
    case unsupportedType(fileExtension: String)
    case fileNotFound(fileName: String)
    case isDirectory(fileName: String)
    case unreadable(fileName: String)
    case notPlayable(fileName: String)
    case noVideoTrack(fileName: String)
    case unsupportedCodec(fileName: String)
    case emptyDuration(fileName: String)
    case loadTimedOut(fileName: String)
    case playbackFailed(fileName: String, reason: String?)
    case accessNotSaved(fileName: String)

    public var errorDescription: String? {
        switch self {
        case .notAFileURL:
            "Only files stored on this Mac can be used."
        case .unsupportedType(let ext):
            ext.isEmpty ? "This file isn't a video Drift can use." : "“.\(ext)” files aren't supported."
        case .fileNotFound(let name):
            "“\(name)” can't be found."
        case .isDirectory(let name):
            "“\(name)” is a folder, not a video."
        case .unreadable(let name):
            "Drift doesn't have permission to read “\(name)”."
        case .notPlayable(let name):
            "“\(name)” can't be played."
        case .noVideoTrack(let name):
            "“\(name)” has no video track."
        case .unsupportedCodec(let name):
            "“\(name)” uses a video format this Mac can't decode."
        case .emptyDuration(let name):
            "“\(name)” is empty."
        case .loadTimedOut(let name):
            "“\(name)” took too long to open."
        case .playbackFailed(let name, _):
            "“\(name)” stopped playing."
        case .accessNotSaved(let name):
            "Drift couldn't remember where “\(name)” is."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .notAFileURL:
            "Download the video to your Mac first, then drop the file here."
        case .unsupportedType:
            "Choose an MP4 or MOV movie file."
        case .fileNotFound:
            "It may have been moved, renamed, deleted, or be on a disconnected drive. Reconnect the drive or choose the video again."
        case .isDirectory:
            "Open the folder and choose a single MP4 or MOV file."
        case .unreadable:
            "Check the file's permissions in Finder (Get Info › Sharing & Permissions), or copy it into your Movies folder."
        case .notPlayable:
            "The file may be damaged or incomplete. Try opening it in QuickTime Player, or export it again as H.264 or HEVC."
        case .noVideoTrack:
            "Audio-only files can't be used as a wallpaper. Choose a file that contains video."
        case .unsupportedCodec:
            "Re-export the video as H.264 or HEVC (QuickTime Player › File › Export As)."
        case .emptyDuration:
            "Choose a video that is at least a fraction of a second long."
        case .loadTimedOut:
            "If the video is on a network or external drive, copy it to your Mac and try again."
        case .playbackFailed(_, let reason):
            [reason, "Choose the video again or pick another one."]
                .compactMap { $0 }.joined(separator: " ")
        case .accessNotSaved:
            "Move the video into your Movies or Documents folder and choose it again."
        }
    }

    /// Single line suited to an alert body or banner.
    public var fullMessage: String {
        [errorDescription, recoverySuggestion].compactMap { $0 }.joined(separator: " ")
    }
}
