import Foundation

public enum Dial: String, CaseIterable, Sendable {
  case start, end, blend, zoom, horizontal, vertical, exposure, contrast, saturation, temperature,
    grain, bloom, vignette, motion, clockSize, clockY, clockX, particles, visualizer, depth, clock,
    hour12, darkClock
  public var limits: ClosedRange<Double> {
    switch self {
    case .zoom: return 1...3
    case .horizontal, .vertical, .temperature: return -1...1
    case .exposure: return -2...2
    case .contrast, .saturation: return 0...2
    case .clockSize: return 0.05...0.32
    case .blend: return 0...2
    default: return 0...1
    }
  }
  var initial: Double {
    switch self {
    case .end, .zoom, .contrast, .saturation: return 1
    case .clockSize: return 0.16
    case .clockY: return 0.78
    case .clockX: return 0.5
    default: return 0
    }
  }
}

public struct Studio: Codable, Equatable, Sendable {
  private var values = [String: Double]()
  public init() {}
  public subscript(d: Dial) -> Double {
    get { values[d.rawValue] ?? d.initial }
    set {
      let v =
        newValue.isFinite ? min(d.limits.upperBound, max(d.limits.lowerBound, newValue)) : d.initial
      values[d.rawValue] = v == d.initial ? nil : v
    }
  }
  public init(from decoder: Decoder) throws {
    let data = try [String: Double](from: decoder)
    for d in Dial.allCases { if let v = data[d.rawValue] { self[d] = v } }
    if self[.end] - self[.start] < 0.001 {
      self[.start] = 0
      self[.end] = 1
    }
  }
  public func encode(to encoder: Encoder) throws { try values.encode(to: encoder) }
  public static let colors: [Dial] = [
    .exposure, .contrast, .saturation, .temperature, .grain, .bloom, .vignette, .motion,
  ]
  public var graded: Bool { Self.colors.contains { self[$0] != $0.initial } }
  public var needsColorFilters: Bool { Self.colors.contains { $0 != .grain && self[$0] != $0.initial } }
  public var renderKey: [Double] {
    (Self.colors.filter { $0 != .grain } + [
      .start, .end, .blend, .visualizer, .clock, .clockX, .clockY, .clockSize, .darkClock, .depth,
      .hour12,
    ]).map { self[$0] }
  }
  public func loop(_ duration: Double) -> (from: Double, to: Double, fade: Double) {
    let minimum = min(duration, 0.25)
    let a = min(duration - minimum, duration * self[.start])
    let b = min(duration, max(a + minimum, duration * self[.end]))
    return (a, b, min(self[.blend], (b - a) * 0.45))
  }
}
