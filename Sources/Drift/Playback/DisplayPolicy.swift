import AppKit
import DriftCore
import IOKit.ps

@MainActor
enum DisplayPolicy {
    static let changed = Notification.Name("DriftDisplayPolicy")
    static func enabled(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    static var economy: Bool { UserDefaults.standard.bool(forKey: "alwaysEco") || battery }
    static var lighterEffects: Bool { enabled("lighterEffects") && economy }

    static var battery: Bool {
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return true }
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return false }
        return IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == "Battery Power"
    }

    static var screens: [NSScreen] {
        let all = NSScreen.screens
        return UserDefaults.standard.bool(forKey: "allDisplays") ? all : Array(all.prefix(1))
    }

    static var refresh: Int {
        screens.map { $0.maximumFramesPerSecond }.min() ?? 60
    }

    static var current: RenderLimit {
        let pixels = screens.map { Int(max($0.frame.width, $0.frame.height) * $0.backingScaleFactor) }.max() ?? 1920
        return RenderLimit(requested: UserDefaults.standard.integer(forKey: "fpsLimit"),
                           refresh: refresh, economical: economy && (enabled("adaptiveFPS") || enabled("adaptiveResolution")), pixels: pixels,
                           adaptiveFPS: enabled("adaptiveFPS"), adaptiveResolution: enabled("adaptiveResolution"))
    }

    static func setIcon(_ name: String) {
        NSApp.applicationIconImage = Bundle.main.url(forResource: name, withExtension: "icns")
            .flatMap { NSImage(contentsOf: $0) }
    }
}
