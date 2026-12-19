import Foundation

/// How the video is laid out on a display whose aspect ratio differs from the video's.
public enum VideoScaling: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Show the whole video, letterboxed with black bars if needed.
    case fit
    /// Cover the whole display, cropping the video edges if needed.
    case fill

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .fit: "Fit"
        case .fill: "Fill"
        }
    }
}

/// The adjustable rendering parameters for a wallpaper. Values are always kept in range:
/// every initializer, setter and decoder clamps them, so the renderer never sees bad input.
public struct WallpaperSettings: Codable, Equatable, Sendable {
    public static let speedRange: ClosedRange<Double> = 0.25...2.0
    public static let speedStep: Double = 0.05
    public static let brightnessRange: ClosedRange<Double> = 0.2...1.0
    public static let brightnessStep: Double = 0.01

    public static let `default` = WallpaperSettings()

    /// Playback rate multiplier (0.25×–2×).
    public var speed: Double {
        didSet { speed = Self.clampSpeed(speed) }
    }

    /// 1.0 shows the video as-is; lower values dim it toward black (minimum 20%).
    public var brightness: Double {
        didSet { brightness = Self.clampBrightness(brightness) }
    }

    public var scaling: VideoScaling
    public var studio = Studio()

    public init(speed: Double = 1.0, brightness: Double = 1.0, scaling: VideoScaling = .fill) {
        self.speed = Self.clampSpeed(speed)
        self.brightness = Self.clampBrightness(brightness)
        self.scaling = scaling
    }

    /// Opacity of the black layer composited over the video. Shared by preview and desktop
    /// so both render identically.
    public var dimmingOpacity: Double { 1.0 - brightness }

    public static func clampSpeed(_ value: Double) -> Double {
        clamp(value, to: speedRange, step: speedStep, fallback: 1.0)
    }

    public static func clampBrightness(_ value: Double) -> Double {
        clamp(value, to: brightnessRange, step: brightnessStep, fallback: 1.0)
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>, step: Double, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        let stepped = (value / step).rounded() * step
        return min(max(stepped, range.lowerBound), range.upperBound)
    }

    // MARK: Codable (tolerant: missing keys fall back to defaults, values are clamped)

    private enum CodingKeys: String, CodingKey { case speed, brightness, scaling, studio }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let speed = (try? container.decodeIfPresent(Double.self, forKey: .speed)) ?? 1.0
        let brightness = (try? container.decodeIfPresent(Double.self, forKey: .brightness)) ?? 1.0
        let scaling = (try? container.decodeIfPresent(VideoScaling.self, forKey: .scaling)) ?? .fill
        self.init(speed: speed, brightness: brightness, scaling: scaling)
        studio = (try? container.decode(Studio.self, forKey: .studio)) ?? Studio()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(speed, forKey: .speed)
        try container.encode(brightness, forKey: .brightness)
        try container.encode(scaling, forKey: .scaling)
        if studio != Studio() { try container.encode(studio, forKey: .studio) }
    }
}

public extension WallpaperSettings {
    var formattedSpeed: String {
        let text = String(format: "%.2f", speed)
            .replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
        return text + "×"
    }

    var formattedBrightness: String { "\(Int((brightness * 100).rounded()))%" }
}
