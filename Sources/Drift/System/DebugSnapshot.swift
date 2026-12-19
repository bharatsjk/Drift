#if DEBUG
import AppKit

/// Debug builds only: `DRIFT_SNAPSHOT=/path/out.png` renders the settings window to a PNG
/// after a short delay and quits. Used to inspect layout without screen-recording permission.
/// Video frames are composited by the window server and are not included in the snapshot.
enum DebugSnapshot {
    @MainActor
    static func scheduleIfRequested(window: @escaping @MainActor () -> NSWindow?) {
        guard let path = ProcessInfo.processInfo.environment["DRIFT_SNAPSHOT"] else { return }
        let delay = Double(ProcessInfo.processInfo.environment["DRIFT_SNAPSHOT_DELAY"] ?? "") ?? 3
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            MainActor.assumeIsolated {
                if let view = window()?.contentView?.superview ?? window()?.contentView,
                   let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                NSApp.terminate(nil)
            }
        }
    }
}
#endif
