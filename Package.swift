// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Drift",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Drift", targets: ["Drift"]),
    ],
    targets: [
        // Pure model, validation and persistence logic. No AppKit, fully unit-tested.
        .target(name: "DriftCore"),
        // AppKit/SwiftUI shell: wallpaper window, playback, settings UI, menu bar.
        .executableTarget(name: "Drift", dependencies: ["DriftCore"]),
        .testTarget(name: "DriftCoreTests", dependencies: ["DriftCore"]),
    ],
    swiftLanguageModes: [.v5]
)
