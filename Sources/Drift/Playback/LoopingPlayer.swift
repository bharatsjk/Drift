import AVFoundation
import DriftCore

/// A muted, seamlessly looping player built on AVQueuePlayer + AVPlayerLooper.
/// Frames go straight from the decoder to an AVPlayerLayer on the GPU; nothing is copied
/// through the CPU per frame. Used by both the desktop wallpaper and the settings preview.
@MainActor
final class LoopingPlayer {
    let limit = DisplayPolicy.current
    let player: AVQueuePlayer
    private var looper: AVPlayerLooper?
    private var gate: ReadinessGate?
    private var healthObservations: [NSKeyValueObservation] = []
    private(set) var url: URL?
    private(set) var isPlaying = false

    /// Called once if playback fails after it started (file deleted, drive ejected…).
    var onFailure: ((MediaError) -> Void)?

    var speed: Double = 1.0 {
        didSet {
            player.defaultRate = Float(speed)
            if isPlaying { player.rate = Float(speed) }
        }
    }

    init() {
        player = AVQueuePlayer()
        player.isMuted = true
        player.volume = 0
        // A wallpaper must never keep the display awake.
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.automaticallyWaitsToMinimizeStalling = false
        player.appliesMediaSelectionCriteriaAutomatically = false
    }

    /// True while the looper and current item are usable.
    var isHealthy: Bool {
        guard let looper, looper.status != .failed, let item = player.currentItem else { return false }
        return item.status != .failed
    }

    /// Loads `url` and returns once the first frame can be shown. Throws without side
    /// effects on the caller's other players if the file can't be played.
    func load(url: URL, studio: Studio = Studio(), timeout: TimeInterval = 15) async throws {
        stop()
        self.url = url
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let template = try await Cinema.item(asset,studio,limit: limit,speed: speed)
        let loop = studio.loop(try await asset.load(.duration).seconds)
        let range = CMTimeRange(start:CMTime(seconds:loop.from+loop.fade,preferredTimescale:60000),end:CMTime(seconds:loop.to,preferredTimescale:60000))
        try Task.checkCancellation()
        let looper: AVPlayerLooper
        if studio[.start] == 0 && studio[.end] == 1 && studio[.blend] == 0 {
            looper = AVPlayerLooper(player:player,templateItem:template)
        } else {
            looper = AVPlayerLooper(player:player,templateItem:template,timeRange:range)
        }
        self.looper = looper

        let gate = ReadinessGate()
        self.gate = gate
        do {
            try await gate.wait(player: player, looper: looper, timeout: timeout, fileName: url.lastPathComponent)
        } catch {
            if self.gate === gate { stop() }
            throw error
        }
        guard self.gate === gate else { throw CancellationError() }
        self.gate = nil
        player.defaultRate = Float(speed)
        observeHealth()
    }

    func play() {
        guard looper != nil else { return }
        isPlaying = true
        player.playImmediately(atRate: Float(speed))
    }

    func pause() {
        isPlaying = false
        player.pause()
        player.cancelPendingPrerolls()
    }

    /// Releases the decoder, items and looper. The player can be reloaded afterwards.
    func stop() {
        gate?.cancel()
        gate = nil
        healthObservations.forEach { $0.invalidate() }
        healthObservations.removeAll()
        looper?.disableLooping()
        looper = nil
        isPlaying = false
        player.pause()
        player.removeAllItems()
    }

    private func observeHealth() {
        guard let looper else { return }
        let check: () -> Void = { [weak self] in
            Task { @MainActor in self?.checkHealth() }
        }
        healthObservations = [
            looper.observe(\.status, options: [.new]) { _, _ in check() },
            player.observe(\.currentItem?.status, options: [.new]) { _, _ in check() },
        ]
    }

    private func checkHealth() {
        guard let looper else { return }
        let itemFailed = player.currentItem?.status == .failed
        guard looper.status == .failed || itemFailed else { return }
        let reason = (looper.error ?? player.currentItem?.error)?.localizedDescription
        let name = url?.lastPathComponent ?? "Video"
        healthObservations.forEach { $0.invalidate() }
        healthObservations.removeAll()
        onFailure?(.playbackFailed(fileName: name, reason: reason))
    }
}

/// Resolves once the looper's first item is ready to display, fails on error or timeout.
@MainActor
private final class ReadinessGate {
    private var continuation: CheckedContinuation<Void, Error>?
    private var observations: [NSKeyValueObservation] = []
    private var timeoutTask: Task<Void, Never>?

    func wait(player: AVQueuePlayer, looper: AVPlayerLooper, timeout: TimeInterval, fileName: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.continuation = continuation
            let poke: () -> Void = { [weak self, weak player, weak looper] in
                Task { @MainActor in
                    self?.evaluate(player: player, looper: looper, fileName: fileName)
                }
            }
            observations = [
                player.observe(\.currentItem?.status, options: [.initial, .new]) { _, _ in poke() },
                looper.observe(\.status, options: [.initial, .new]) { _, _ in poke() },
            ]
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.finish(.failure(MediaError.loadTimedOut(fileName: fileName)))
            }
        }
    }

    func cancel() {
        finish(.failure(CancellationError()))
    }

    private func evaluate(player: AVQueuePlayer?, looper: AVPlayerLooper?, fileName: String) {
        guard let player, let looper else { return }
        if looper.status == .failed {
            finish(.failure(MediaError.playbackFailed(fileName: fileName, reason: looper.error?.localizedDescription)))
            return
        }
        guard let item = player.currentItem else { return }
        switch item.status {
        case .readyToPlay:
            finish(.success(()))
        case .failed:
            finish(.failure(MediaError.playbackFailed(fileName: fileName, reason: item.error?.localizedDescription)))
        default:
            break
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        timeoutTask?.cancel()
        timeoutTask = nil
        continuation.resume(with: result)
    }
}
