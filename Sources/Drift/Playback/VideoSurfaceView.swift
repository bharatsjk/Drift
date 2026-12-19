import AppKit
import AVFoundation
import DriftCore
import SwiftUI

/// Layer-hosting view that renders a player and applies `WallpaperSettings`.
/// The same view renders the desktop and the preview, so both look identical:
/// scaling maps to the layer's video gravity and brightness to a black overlay
/// composited by the window server (no per-frame CPU work).
final class VideoSurfaceView: NSView {
    private let rootLayer = CALayer()
    private let playerLayer = AVPlayerLayer()
    private var sparks: Sparks?
    private var grain: CALayer?
    private var rateObserver: NSKeyValueObservation?
    private var rectObserver: NSKeyValueObservation?
    private var economy = DisplayPolicy.lighterEffects
    private var activeParticles = 0.0
    private var studio = Studio()
    private let dimLayer = CALayer()

    var player: AVPlayer? {
        get { playerLayer.player }
        set { if playerLayer.player !== newValue { playerLayer.player = newValue; watchPlayback() } }
    }

    var cornerRadius: CGFloat = 0 {
        didSet { rootLayer.cornerRadius = cornerRadius }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureLayers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureLayers()
    }

    private func configureLayers() {
        let noAnimations: [String: CAAction] = [
            "bounds": NSNull(), "position": NSNull(), "frame": NSNull(),
            "opacity": NSNull(), "contents": NSNull(), "hidden": NSNull(),
        ]
        rootLayer.backgroundColor = NSColor.black.cgColor
        rootLayer.masksToBounds = true
        rootLayer.cornerCurve = .continuous
        rootLayer.actions = noAnimations

        playerLayer.backgroundColor = NSColor.black.cgColor
        playerLayer.actions = noAnimations
        playerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]

        dimLayer.backgroundColor = NSColor.black.cgColor
        dimLayer.opacity = 0
        dimLayer.actions = noAnimations
        dimLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]

        rootLayer.addSublayer(playerLayer)
        rootLayer.addSublayer(dimLayer)


        // Layer-hosting: assign the layer before enabling wantsLayer.
        layer = rootLayer
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        NotificationCenter.default.addObserver(self, selector: #selector(powerChanged), name: DisplayPolicy.changed, object: nil)
        apply(.default)
    }

    func apply(_ settings: WallpaperSettings) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let previous = studio
        studio = settings.studio
        playerLayer.videoGravity = settings.scaling == .fit ? .resizeAspect : .resizeAspectFill
        if previous[.grain] != studio[.grain] || previous[.particles] != studio[.particles] {
            if studio[.grain] > 0 {
                if grain == nil {
                    let layer = CALayer()
                    layer.contents = Self.noise
                    rootLayer.insertSublayer(layer, below: dimLayer)
                    grain = layer
                    rectObserver = playerLayer.observe(\.videoRect, options: [.new]) { [weak self] _, _ in
                        Task { @MainActor in self?.positionGrain() }
                    }
                }
                grain?.opacity = Float(studio[.grain] * 0.2)
            } else {
                rectObserver = nil
                grain?.removeFromSuperlayer()
                grain = nil
            }
            if studio[.particles] > 0 && sparks == nil {
                let emitter = Sparks()
                rootLayer.addSublayer(emitter.layer)
                sparks = emitter
            }
            watchPlayback()
            if studio[.particles] == 0 {
                sparks?.layer.removeFromSuperlayer()
                sparks = nil
            }
        }
        layoutLayers()
        dimLayer.opacity = Float(settings.dimmingOpacity)
        CATransaction.commit()
    }

    // Share one grayscale texture across surfaces. Core Animation varies its
    // crop at 12 Hz without pulling decoded video frames into Core Image.
    private static let noise: CGImage? = {
        let w = 1536, h = 960
        var bytes = Data(count: w * h)
        bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            arc4random_buf(buffer.baseAddress!, buffer.count)
        }
        guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8,
                       bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: [], provider: provider, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }()

    private func positionGrain() {
        guard let grain else { return }
        let rect = playerLayer.videoRect.intersection(playerLayer.bounds)
        grain.frame = rect.isEmpty ? .zero : playerLayer.convert(rect, to: rootLayer)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let name = NSWindow.didChangeOcclusionStateNotification
        NotificationCenter.default.removeObserver(self, name: name, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(refreshEffects), name: name, object: window)
        }
        refreshEffects()
    }

    private func watchPlayback() {
        rateObserver = nil
        if grain != nil || studio[.particles] > 0 {
            rateObserver = player?.observe(\.rate, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.refreshEffects() }
            }
        }
        refreshEffects()
    }

    @objc private func powerChanged() {
        let lighter = DisplayPolicy.lighterEffects
        guard lighter != economy else { return }
        economy = lighter
        grain?.removeAnimation(forKey: "noise")
        activeParticles = -1
        refreshEffects()
    }

    @objc private func refreshEffects() {
        let running = (player?.rate ?? 0) > 0 && window?.occlusionState.contains(.visible) == true
        let amount = running ? studio[.particles] : 0
        if amount != activeParticles {
            activeParticles = amount
            sparks?.update(self, amount: amount, economy: economy)
        }
        guard let grain else { return }
        if !running {
            grain.removeAnimation(forKey: "noise")
        } else if grain.animation(forKey: "noise") == nil {
            let animation = CAKeyframeAnimation(keyPath: "contentsRect")
            animation.values = (0..<36).map { _ in
                NSValue(rect: CGRect(x: CGFloat.random(in: 0...0.125), y: CGFloat.random(in: 0...0.125),
                                     width: 0.875, height: 0.875))
            }
            animation.calculationMode = .discrete
            animation.duration = economy ? 6 : 3
            animation.repeatCount = .infinity
            grain.add(animation, forKey: "noise")
        }
    }

    override var isOpaque: Bool { cornerRadius == 0 }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutLayers()
    }

    override func layout() {
        super.layout()
        layoutLayers()
    }

    private func layoutLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let b = rootLayer.bounds
        let z = studio[.zoom]
        let dx = b.width*(z-1)/2, dy = b.height*(z-1)/2
        playerLayer.frame = b.insetBy(dx:-dx,dy:-dy).offsetBy(dx:dx*studio[.horizontal],dy:dy*studio[.vertical])
        sparks?.layer.frame = b
        positionGrain()
        dimLayer.frame = rootLayer.bounds
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        rootLayer.contentsScale = scale
        playerLayer.contentsScale = scale
        dimLayer.contentsScale = scale
    }

    /// Never intercept clicks or drags; the desktop and SwiftUI drop target sit behind.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// SwiftUI wrapper used by the settings preview.
struct VideoSurface: NSViewRepresentable {
    let player: AVPlayer?
    let settings: WallpaperSettings
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> VideoSurfaceView {
        let view = VideoSurfaceView()
        view.cornerRadius = cornerRadius
        return view
    }

    func updateNSView(_ view: VideoSurfaceView, context: Context) {
        view.player = player
        view.cornerRadius = cornerRadius
        view.apply(settings)
    }

    static func dismantleNSView(_ view: VideoSurfaceView, coordinator: ()) {
        view.player = nil
    }
}
