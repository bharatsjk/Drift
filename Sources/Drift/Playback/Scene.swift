import AppKit
import CoreImage
import DriftCore
import Vision

final class Scene: @unchecked Sendable {
  private var last = -1.0
  private var mask: CIImage?
  private var stamp: CIImage?
  private var minute = -1
  private let lock = NSLock()
  private lazy var context = CIContext(options: [.cacheIntermediates: false])

  func clock(_ image: CIImage, time: Double, settings s: Studio) -> CIImage {
    lock.lock()
    defer { lock.unlock() }
    let now = Date()
    let key = Int(now.timeIntervalSince1970 / 60)
    if minute != key {
      let formatter = DateFormatter()
      formatter.dateFormat = s[.hour12] > 0 ? "h:mm" : "HH:mm"
      let text = NSAttributedString(
        string: formatter.string(from: now),
        attributes: [
          .font: NSFont.monospacedDigitSystemFont(ofSize: 240, weight: .bold),
          .foregroundColor: s[.darkClock] > 0 ? NSColor.black : NSColor.white,
        ])
      stamp =
        CIFilter(name: "CIAttributedTextImageGenerator", parameters: ["inputText": text])?
        .outputImage
      minute = key
    }
    guard let stamp, stamp.extent.height > 0 else { return image }
    let rect = image.extent
    let scale = min(
      rect.width * 0.95 / stamp.extent.width, rect.height * s[.clockSize] / stamp.extent.height)
    let sized = stamp.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let x = (rect.width - sized.extent.width) * s[.clockX]
    let y = (rect.height - sized.extent.height) * s[.clockY]
    let painted = sized.transformed(
      by: CGAffineTransform(translationX: x - sized.extent.minX, y: y - sized.extent.minY)
    ).composited(over: image)
    guard s[.depth] > 0 else { return painted }
    // Limit subject inference to eight small frames per second.
    if abs(time - last) >= 0.125 {
      last = time
      let k = 384 / max(rect.width, rect.height)
      let small = image.transformed(by: CGAffineTransform(scaleX: k, y: k))
      if let cg = context.createCGImage(small, from: small.extent) {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cg)
        mask = nil
        if (try? handler.perform([request])) != nil, let result = request.results?.first,
          let buffer = try? result.generateScaledMaskForImage(
            forInstances: result.allInstances, from: handler)
        {
          let m = CIImage(cvPixelBuffer: buffer)
          mask = m.transformed(
            by: CGAffineTransform(
              scaleX: rect.width / m.extent.width, y: rect.height / m.extent.height))
        }
      }
    }
    guard let mask else { return painted }
    return image.applyingFilter(
      "CIBlendWithMask", parameters: ["inputMaskImage": mask, "inputBackgroundImage": painted])
  }
}

@MainActor
final class Sparks {
  let layer = CAEmitterLayer()
  private var timer: Timer?
  init() {
    let cell = CAEmitterCell()
    let dot = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
      NSGradient(starting: .white, ending: .clear)?.draw(
        in: NSBezierPath(ovalIn: rect), relativeCenterPosition: .zero)
      return true
    }
    cell.contents = dot.cgImage(forProposedRect: nil, context: nil, hints: nil)
    cell.birthRate = 22
    cell.lifetime = 5
    cell.velocity = 54
    cell.velocityRange = 45
    cell.emissionRange = .pi * 2
    cell.alphaSpeed = -0.2
    cell.scale = 0.5
    cell.scaleRange = 0.35
    layer.emitterShape = .rectangle
    layer.emitterCells = [cell]
    layer.birthRate = 0
  }
  func update(_ view: NSView, amount: Double, economy: Bool) {
    timer?.invalidate()
    timer = nil
    layer.birthRate = Float(amount * (economy ? 0.5 : 1))
    layer.isHidden = amount == 0
    guard amount > 0 else { return }
    layer.emitterPosition = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
    layer.emitterSize = view.bounds.size
    timer = Timer.scheduledTimer(withTimeInterval: economy ? 0.125 : 0.05, repeats: true) {
      [weak view, weak self] timer in
      MainActor.assumeIsolated {
        guard let self, let view else {
          timer.invalidate()
          return
        }
        guard let window = view.window, window.occlusionState.contains(.visible),
          (view as? VideoSurfaceView)?.player?.rate ?? 0 > 0
        else {
          self.layer.speed = 0
          return
        }
        if self.layer.speed != 1 { self.layer.speed = 1 }
        let p = view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.layer.emitterPosition =
          view.bounds.contains(p) ? p : CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        self.layer.emitterSize = CGSize(
          width: view.bounds.width * 0.55, height: view.bounds.height * 0.55)
        CATransaction.commit()
      }
    }
    timer?.tolerance = 0.01
  }
}
