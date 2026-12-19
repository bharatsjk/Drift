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
    private let sparks = Sparks()
    private var studio = Studio()
    private let dimLayer = CALayer()

    var player: AVPlayer? {
        get { playerLayer.player }
        set { if playerLayer.player !== newValue { playerLayer.player = newValue } }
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
        rootLayer.addSublayer(sparks.layer)

        // Layer-hosting: assign the layer before enabling wantsLayer.
        layer = rootLayer
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        apply(.default)
    }

    func apply(_ settings: WallpaperSettings) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if studio[.particles] != settings.studio[.particles] {
            sparks.update(self,amount:settings.studio[.particles])
        }
        studio = settings.studio
        layoutLayers()
        playerLayer.videoGravity = settings.scaling == .fit ? .resizeAspect : .resizeAspectFill
        dimLayer.opacity = Float(settings.dimmingOpacity)
        CATransaction.commit()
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
        sparks.layer.frame = b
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
