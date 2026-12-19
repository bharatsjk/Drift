import Foundation
import Observation

/// Mirrors `SMAppService.Status` without importing ServiceManagement, so the logic is testable
/// with a fake and tests never touch the real login items.
public enum LoginItemStatus: Equatable, Sendable {
    case enabled
    case notRegistered
    case requiresApproval
    case notFound
}

public protocol LoginItemService: AnyObject {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
    func openSystemSettings()
}

/// Opt-in "Open at Login" with a clear status line and a manual fallback when macOS refuses
/// registration (for example an ad-hoc signed copy outside /Applications).
@Observable
public final class LoginItemController {
    @ObservationIgnored private let service: LoginItemService
    @ObservationIgnored private let isInApplicationsFolder: Bool

    public private(set) var status: LoginItemStatus
    public private(set) var lastErrorDescription: String?

    public init(service: LoginItemService, isInApplicationsFolder: Bool) {
        self.service = service
        self.isInApplicationsFolder = isInApplicationsFolder
        self.status = service.status
    }

    /// The switch is on when the user opted in, even if macOS still needs approval.
    public var isEnabled: Bool { status == .enabled || status == .requiresApproval }

    public var needsAttention: Bool { status == .requiresApproval || lastErrorDescription != nil }

    /// Whether to offer the "Open Login Items Settings" fallback button.
    public var offersSystemSettings: Bool { needsAttention || status == .notFound }

    public var statusMessage: String {
        if let lastErrorDescription {
            let location = isInApplicationsFolder
                ? ""
                : " Move Drift to the Applications folder and try again, or"
            let tail = isInApplicationsFolder ? " Add Drift manually in" : " add it manually in"
            return "macOS couldn't register Drift: \(lastErrorDescription).\(location)\(tail) System Settings › General › Login Items."
        }
        switch status {
        case .enabled:
            return "Drift opens automatically when you log in."
        case .notRegistered:
            return "Drift won't open at login."
        case .requiresApproval:
            return "Waiting for approval: allow Drift in System Settings › General › Login Items."
        case .notFound:
            return isInApplicationsFolder
                ? "macOS can't find this copy of Drift. Add it manually in System Settings › General › Login Items."
                : "Move Drift to the Applications folder to open it at login."
        }
    }

    public func refresh() {
        status = service.status
    }

    public func setEnabled(_ enabled: Bool) {
        lastErrorDescription = nil
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            lastErrorDescription = (error as NSError).localizedDescription
                .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        }
        refresh()
    }

    public func openSystemSettings() {
        service.openSystemSettings()
    }
}
