import Foundation

public enum PlaybackBudget {
    // Only crossfade head frames are cached. Keep their total RGBA pixel budget
    // under 24 MiB, including for portrait and square media.
    public static func blendFrames(seconds: Double) -> (count: Int, side: Int) {
        let count = max(2, Int(ceil(min(2, max(0, seconds)) * 20)))
        let side = Int(sqrt(Double(24 * 1024 * 1024 / (4 * count))))
        return (count, min(1280, side / 16 * 16))
    }

    public static func canShare(_ preview: WallpaperSettings, _ desktop: WallpaperSettings) -> Bool {
        preview.speed == desktop.speed && preview.studio.renderKey == desktop.studio.renderKey
    }
}

public struct RenderLimit: Equatable, Sendable {
    public let fps: Int
    public let economical: Bool
    public let longEdge: Int

    public init(requested: Int, refresh: Int, economical: Bool, pixels: Int, adaptiveFPS: Bool = true, adaptiveResolution: Bool = true) {
        let ceiling = refresh >= 120 ? 120 : 60
        let choice = [24, 30, 60, 120].contains(requested) ? requested : 60
        fps = min(choice, ceiling, economical && adaptiveFPS ? 24 : 120, refresh > 0 ? refresh : 60)
        self.economical = economical
        longEdge = adaptiveResolution ? min(max(2, pixels), economical ? 1920 : Int.max) : Int.max
    }

    public func mediaFPS(speed: Double) -> Double {
        Double(fps) / max(0.25, speed)
    }
}
