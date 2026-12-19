import AVFoundation
import CoreImage
import DriftCore

enum Cinema {
  static func grade(_ source: CIImage, _ s: Studio) -> CIImage {
    let rect = source.extent
    var image = source
    func effect(_ name: String, _ params: [String: Any]) {
      image = image.applyingFilter(name, parameters: params)
    }
    if s[.exposure] != 0 { effect("CIExposureAdjust", ["inputEV": s[.exposure]]) }
    if s[.contrast] != 1 || s[.saturation] != 1 {
      effect("CIColorControls", ["inputContrast": s[.contrast], "inputSaturation": s[.saturation]])
    }
    if s[.temperature] != 0 {
      effect(
        "CITemperatureAndTint", ["inputNeutral": CIVector(x: 6500 + 3000 * s[.temperature], y: 0)])
    }
    if s[.motion] > 0 || s[.bloom] > 0 { image = image.clampedToExtent() }
    if s[.motion] > 0 { effect("CIMotionBlur", ["inputRadius": s[.motion] * rect.width / 70]) }
    if s[.bloom] > 0 {
      effect("CIBloom", ["inputRadius": rect.width / 120, "inputIntensity": s[.bloom]])
    }
    image = image.cropped(to: rect)
    if s[.vignette] > 0 {
      effect("CIVignette", ["inputIntensity": s[.vignette] * 2, "inputRadius": 1])
    }
    if s[.grain] > 0, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage {
      let n = noise.transformed(by: CGAffineTransform(translationX: .random(in: 0...100), y: 0))
        .cropped(to: rect).applyingFilter("CIColorControls", parameters: ["inputSaturation": 0])
      effect("CIDissolveTransition", ["inputTargetImage": n, "inputTime": s[.grain] * 0.2])
    }
    return image.cropped(to: rect)
  }

  @MainActor static func item(_ asset: AVURLAsset, _ s: Studio) async throws -> AVPlayerItem {
    let duration = try await asset.load(.duration).seconds
    guard duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
    let loop = s.loop(duration)
    var frames = [CIImage]()
    if loop.fade > 0 {
      let reader = AVAssetImageGenerator(asset: asset)
      reader.appliesPreferredTrackTransform = true
      reader.maximumSize = CGSize(width: 1280, height: 1280)
      reader.requestedTimeToleranceAfter = .zero
      reader.requestedTimeToleranceBefore = .zero
      let count = max(2, Int(ceil(loop.fade * 20)))
      for i in 0..<count {
        try Task.checkCancellation()
        let time = loop.from + loop.fade * Double(i) / Double(count)
        let frame = try await reader.image(at: CMTime(seconds: time, preferredTimescale: 600))
        frames.append(CIImage(cgImage: frame.image))
      }
    }
    let template = AVPlayerItem(asset: asset)
    if s[.clock] > 0 || s.graded || !frames.isEmpty || s[.visualizer] > 0 {
      let audio = s[.visualizer] > 0 ? try await amplitudes(asset) : []
      let scene = Scene()
      template.videoComposition = AVVideoComposition(asset: asset) { [frames] request in
        var image = request.sourceImage
        let rect = image.extent
        let seconds = request.compositionTime.seconds
        let progress = (seconds - loop.to + loop.fade) / max(0.00001, loop.fade)
        if progress > 0, !frames.isEmpty {
          let frame = frames[min(frames.count - 1, Int(progress * Double(frames.count)))]
          let scaled = frame.transformed(
            by: CGAffineTransform(
              scaleX: rect.width / frame.extent.width, y: rect.height / frame.extent.height))
          image = image.applyingFilter(
            "CIDissolveTransition",
            parameters: ["inputTargetImage": scaled, "inputTime": min(1, progress)])
        }
        image = grade(image, s)
        if !audio.isEmpty {
          let width = rect.width / 100
          for j in 0..<40 {
            let index = Int(seconds * 30) - abs(j - 20)
            guard audio.indices.contains(index) else { continue }
            let bar = CGRect(
              x: rect.width * 0.3 + CGFloat(j) * width, y: rect.height * 0.08, width: width * 0.62,
              height: rect.height * (0.004 + 0.10 * audio[index]))
            image = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 0.8)).cropped(to: bar)
              .composited(over: image)
          }
        }
        if s[.clock] > 0 { image = scene.clock(image, time: seconds, settings: s) }
        request.finish(with: image.cropped(to: rect), context: nil)
      }
    }
    return template
  }

  // A short history of RMS samples creates a mirrored waveform. No microphone capture.
  static func amplitudes(_ asset: AVAsset) async throws -> [Double] {
    guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
      throw NSError(
        domain: "Drift", code: 1,
        userInfo: [
          NSLocalizedDescriptionKey:
            "This video has no soundtrack. Turn off the visualizer or choose a video with audio."
        ])
    }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
      ])
    guard reader.canAdd(output) else { throw CocoaError(.fileReadCorruptFile) }
    reader.add(output)
    guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
    var result = [Double]()
    while let sample = output.copyNextSampleBuffer() {
      try Task.checkCancellation()
      guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
      let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
      guard t.isFinite, t >= 0, t < 86400 else { continue }
      let i = Int(t * 30)
      var buffer = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(block) / 2)
      guard !buffer.isEmpty else { continue }
      let status = buffer.withUnsafeMutableBytes { bytes in
        CMBlockBufferCopyDataBytes(
          block, atOffset: 0, dataLength: bytes.count, destination: bytes.baseAddress!)
      }
      guard status == 0, !buffer.isEmpty else { continue }
      let power = buffer.reduce(0.0) { $0 + Double($1) * Double($1) }
      let rms = min(1, sqrt(power / Double(buffer.count)) / 8000)
      if i >= result.count { result += Array(repeating: rms, count: i - result.count + 1) }
      result[i] = max(result[i], rms)
    }
    if let error = reader.error { throw error }
    return result
  }
}
