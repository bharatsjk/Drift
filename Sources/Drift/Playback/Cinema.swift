import AVFoundation
import CoreImage
import Accelerate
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
    return image.cropped(to: rect)
  }

  @MainActor static func item(_ asset: AVURLAsset, _ s: Studio, limit: RenderLimit, speed: Double = 1) async throws -> AVPlayerItem {
    let length = try await asset.load(.duration)
    let duration = length.seconds
    guard duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
    let loop = s.loop(duration)
    var frames = [CIImage]()
    if loop.fade > 0 {
      let reader = AVAssetImageGenerator(asset: asset)
      reader.appliesPreferredTrackTransform = true
      let (count, side) = PlaybackBudget.blendFrames(seconds: loop.fade)
      reader.maximumSize = CGSize(width: side, height: side)
      frames.reserveCapacity(count)
      reader.requestedTimeToleranceAfter = .zero
      reader.requestedTimeToleranceBefore = .zero
      for i in 0..<count {
        try Task.checkCancellation()
        let time = loop.from + loop.fade * Double(i) / Double(count)
        let frame = try await reader.image(at: CMTime(seconds: time, preferredTimescale: 600))
        frames.append(CIImage(cgImage: frame.image))
      }
    }
    // Muting alone can keep Core Audio active and block idle sleep. Preserve
    // source timing and transforms, but never queue audio for silent playback.
    // The visualizer still analyzes the original asset independently.
    let playback: AVAsset
    if try await asset.loadTracks(withMediaType: .audio).isEmpty {
      playback = asset
    } else {
      let composition = AVMutableComposition()
      try await composition.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: asset, at: .zero)
      for track in composition.tracks where track.mediaType == .audio {
        composition.removeTrack(track)
      }
      playback = composition
    }
    let template = AVPlayerItem(asset: playback)
    if s[.clock] > 0 || s.needsColorFilters || !frames.isEmpty || s[.visualizer] > 0 {
      let audio = s[.visualizer] > 0 ? try await amplitudes(asset) : []
      let scene = s[.clock] > 0 ? Scene() : nil
      let gradeEnabled = s.needsColorFilters
      template.videoComposition = AVVideoComposition(asset: playback) { [frames] request in
        var image = request.sourceImage
        let target = request.renderSize
        if target.width > 0, target.height > 0, image.extent.width > 0, image.extent.height > 0,
           image.extent.size != target {
          image = image.transformed(by: CGAffineTransform(scaleX: target.width / image.extent.width,
                                                         y: target.height / image.extent.height))
        }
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
        if gradeEnabled { image = grade(image, s) }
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
        if let scene { image = scene.clock(image, time: seconds, settings: s) }
        request.finish(with: image.cropped(to: rect), context: nil)
      }
    }
    if let track = try await asset.loadTracks(withMediaType: .video).first {
      let nominal = Double(try await track.load(.nominalFrameRate))
      let cap = limit.mediaFPS(speed: speed)
      let size = try await track.load(.naturalSize)
      let ratio = min(1, Double(limit.longEdge) / max(1, size.width, size.height))
      template.preferredMaximumResolution = CGSize(width: size.width * ratio, height: size.height * ratio)
      // Keep the direct decoder path unless we already need a compositor
      // or the source would exceed the selected presentation rate.
      if let existing = template.videoComposition {
        guard let composition = existing.mutableCopy() as? AVMutableVideoComposition else {
          throw CocoaError(.featureUnsupported)
        }
        if ratio < 1 {
          composition.renderSize = scaledSize(existing.renderSize, ratio)
        }
        setCadence(composition, nominal: nominal, cap: cap)
        template.videoComposition = composition
      } else if nominal > cap || nominal <= 0 || (limit.economical && ratio < 1) {
        let composition = AVMutableVideoComposition()
        let transform = try await track.load(.preferredTransform)
        let rect = CGRect(origin: .zero, size: size).applying(transform)
        let scaled = transform.concatenating(CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
          .concatenating(CGAffineTransform(scaleX: ratio, y: ratio))
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: try await playback.loadTracks(withMediaType: .video).first ?? track)
        layer.setTransform(scaled, at: .zero)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: length)
        instruction.layerInstructions = [layer]
        composition.instructions = [instruction]
        composition.renderSize = scaledSize(rect.size, ratio)
        setCadence(composition, nominal: nominal, cap: cap)
        template.videoComposition = composition
      }
    }
    return template
  }

  private static func scaledSize(_ size: CGSize, _ ratio: CGFloat) -> CGSize {
    CGSize(width: max(2, floor(size.width * ratio / 2) * 2),
           height: max(2, floor(size.height * ratio / 2) * 2))
  }

  private static func setCadence(_ composition: AVMutableVideoComposition, nominal: Double, cap: Double) {
    let rate = nominal > 0 ? min(nominal, cap) : cap
    composition.sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid
    composition.frameDuration = CMTime(value: Int64(ceil(60000 / rate)), timescale: 60000)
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
    output.alwaysCopiesSampleData = false
    reader.add(output)
    guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
    var result = [Double]()
    var buffer = [Int16]()
    var floats = [Float]()
    while let sample = output.copyNextSampleBuffer() {
      try Task.checkCancellation()
      guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
      let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
      guard t.isFinite, t >= 0, t < 86400 else { continue }
      let i = Int(t * 30)
      let count = CMBlockBufferGetDataLength(block) / 2
      guard count > 0 else { continue }
      if buffer.count < count {
        buffer = Array(repeating: 0, count: count)
        floats = Array(repeating: 0, count: count)
      }
      let status = buffer.withUnsafeMutableBytes { bytes in
        CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * 2, destination: bytes.baseAddress!)
      }
      guard status == 0 else { continue }
      var level: Float = 0
      vDSP_vflt16(buffer, 1, &floats, 1, vDSP_Length(count))
      vDSP_rmsqv(floats, 1, &level, vDSP_Length(count))
      let rms = min(1, Double(level) / 8000)
      if i >= result.count { result += Array(repeating: rms, count: i - result.count + 1) }
      result[i] = max(result[i], rms)
    }
    if let error = reader.error { throw error }
    return result
  }
}
