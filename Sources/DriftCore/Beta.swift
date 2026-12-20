import Foundation

public struct Clip: Codable, Identifiable, Sendable {
    public var folders: Set<UUID>?
    public var url: URL
    public var settings: WallpaperSettings
    public var queued = false
    public var favorite: Bool?
    public var lastUsed: Date?
    public var id: URL { url }
    public init(url: URL, settings: WallpaperSettings) {
        self.url = url
        self.settings = settings
    }
}

public enum Mode: String, CaseIterable {
    case eco = "Eco", balanced = "Balanced", performance = "Performance"
    public func install(in defaults: UserDefaults) {
        defaults.set(self == .eco ? 24 : self == .balanced ? 60 : 120, forKey: "fpsLimit")
        for key in ["adaptiveFPS", "adaptiveResolution", "lighterEffects"] {
            defaults.set(self != .performance, forKey: key)
        }
        defaults.set(self == .eco, forKey: "alwaysEco")
    }
}

public struct Release: Decodable {
    public static let current = "v1.0.0"
    public let tag_name: String
    public let draft: Bool
    public struct Asset: Decodable { public let name: String }
    public let assets: [Asset]

    // Accept only Drift's numeric stable and beta tags. Stable outranks its betas.
    public static func rank(_ tag: String) -> [Int]? {
        let parts = String(tag.dropFirst(tag.first == "v" ? 1 : 0)).components(separatedBy: "-beta.")
        let numbers = parts[0].components(separatedBy: ".")
        guard numbers.count == 3, parts.count <= 2 else { return nil }
        var result = [Int]()
        for n in numbers + Array(parts.dropFirst()) {
            guard !n.isEmpty, n.allSatisfy({ $0.isNumber }), let value = Int(n) else { return nil }
            result.append(value)
        }
        return result.count == 3 ? result + [Int.max] : result
    }
    public static func newest(_ data: Data) throws -> Release? {
        let all = try JSONDecoder().decode([Release].self, from: data)
        return all.filter { !$0.draft && (rank(current) ?? []).lexicographicallyPrecedes(rank($0.tag_name) ?? []) }
            .max { (rank($0.tag_name) ?? []).lexicographicallyPrecedes(rank($1.tag_name) ?? []) }
    }
    public var destination: URL {
        let base = "https://github.com/bharatsjk/Drift/releases/"
        let filename = "Drift-\(tag_name)-macOS-arm64.zip"
        let path = assets.contains { $0.name == filename } ? "download/\(tag_name)/\(filename)" : "tag/\(tag_name)"
        return URL(string: base + path)!
    }
}
