import AVFoundation

/// File playback through `AVAudioEngine`: player → 10-band EQ → mixer → output.
///
/// The public API must be used from the main thread. The class is deliberately
/// not `@MainActor`: the tap and completion closures run on audio threads, and
/// closures created in a main-actor context would trap there under Swift 6.
final class AudioEngine: @unchecked Sendable {
    struct FileInfo: Sendable {
        let duration: TimeInterval
        let sampleRate: Double
        let channelCount: Int
    }

    static let eqFrequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let gainRange: ClosedRange<Float> = -12...12

    /// Called on the main thread when a track plays through to its end.
    var onFinish: (@MainActor @Sendable () -> Void)?
    /// Called on the main thread with fresh spectrum levels while playing.
    var onSpectrum: (@MainActor @Sendable ([Float]) -> Void)?

    private(set) var isPlaying = false

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: AudioEngine.eqFrequencies.count)
    private let analyzer = SpectrumAnalyzer()

    private var file: AVAudioFile?
    private var connectedFormat: AVAudioFormat?
    /// File frame at which the pending or next schedule begins.
    private var startFrame: AVAudioFramePosition = 0
    private var lastKnownFrame: AVAudioFramePosition = 0
    private var isScheduled = false
    /// Bumped on every schedule and stop, so a stale completion is ignored.
    private var generation = 0
    private var configObserver: NSObjectProtocol?

    init() {
        engine.attach(player)
        engine.attach(eq)
        for (band, frequency) in zip(eq.bands, Self.eqFrequencies) {
            band.filterType = .parametric
            band.frequency = frequency
            band.bandwidth = 1
            band.gain = 0
            band.bypass = false
        }
        connect(format: nil)

        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            DispatchQueue.main.async { self?.recoverFromConfigurationChange() }
        }
    }

    deinit {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        eq.removeTap(onBus: 0)
        engine.stop()
    }

    // MARK: Settings

    var volume: Float {
        get { engine.mainMixerNode.outputVolume }
        set { engine.mainMixerNode.outputVolume = min(max(newValue, 0), 1) }
    }

    var eqEnabled: Bool {
        get { !eq.bypass }
        set { eq.bypass = !newValue }
    }

    var preamp: Float {
        get { eq.globalGain }
        set { eq.globalGain = newValue }
    }

    func setGain(_ gain: Float, band: Int) {
        guard eq.bands.indices.contains(band) else { return }
        eq.bands[band].gain = gain
    }

    // MARK: Transport

    /// Opens a file and makes it the current one, stopped at the start.
    @discardableResult
    func load(_ url: URL) throws -> FileInfo {
        let newFile = try AVAudioFile(forReading: url)
        haltPlayer()
        let format = newFile.processingFormat
        if format != connectedFormat { connect(format: format) }
        file = newFile
        startFrame = 0
        lastKnownFrame = 0
        return FileInfo(
            duration: Double(newFile.length) / format.sampleRate,
            sampleRate: format.sampleRate,
            channelCount: Int(format.channelCount)
        )
    }

    func play() throws {
        guard let file, !isPlaying else { return }
        if !engine.isRunning { try engine.start() }
        if !isScheduled { schedule(file, from: startFrame) }
        player.play()
        isPlaying = true
    }

    /// Pauses, keeping the position. The engine is paused too, so the audio
    /// device is released while nothing is playing.
    func pause() {
        guard isPlaying else { return }
        let frame = currentFrame
        haltPlayer()
        startFrame = frame
        lastKnownFrame = frame
        engine.pause()
    }

    /// Stops and rewinds to the start of the current file.
    func stop() {
        haltPlayer()
        startFrame = 0
        lastKnownFrame = 0
        engine.pause()
    }

    func seek(to seconds: TimeInterval) {
        guard let file else { return }
        let sampleRate = file.processingFormat.sampleRate
        let frame = min(max(AVAudioFramePosition(seconds * sampleRate), 0), file.length)
        let wasPlaying = isPlaying
        haltPlayer()
        startFrame = frame
        lastKnownFrame = frame
        if wasPlaying {
            schedule(file, from: frame)
            player.play()
            isPlaying = true
        }
    }

    var currentTime: TimeInterval {
        guard let file else { return 0 }
        return Double(currentFrame) / file.processingFormat.sampleRate
    }

    // MARK: Internals

    private var currentFrame: AVAudioFramePosition {
        guard let file else { return 0 }
        if isPlaying,
           let nodeTime = player.lastRenderTime, nodeTime.isSampleTimeValid,
           let playerTime = player.playerTime(forNodeTime: nodeTime) {
            // Player time restarts at zero on every play() after a stop().
            lastKnownFrame = min(max(startFrame + playerTime.sampleTime, 0), file.length)
        }
        return lastKnownFrame
    }

    private func haltPlayer() {
        generation += 1
        player.stop()
        isScheduled = false
        isPlaying = false
    }

    private func schedule(_ file: AVAudioFile, from frame: AVAudioFramePosition) {
        generation += 1
        let scheduledGeneration = generation
        startFrame = frame
        isScheduled = true
        let remaining = file.length - frame
        guard remaining > 0 else {
            DispatchQueue.main.async { [weak self] in self?.finished(scheduledGeneration) }
            return
        }
        let frameCount = AVAudioFrameCount(min(remaining, AVAudioFramePosition(UInt32.max)))
        // The handler also fires when the node is stopped; the generation
        // check tells a natural end apart from a stop or a seek.
        player.scheduleSegment(
            file, startingFrame: frame, frameCount: frameCount, at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            DispatchQueue.main.async { self?.finished(scheduledGeneration) }
        }
    }

    private func finished(_ scheduledGeneration: Int) {
        guard scheduledGeneration == generation else { return }
        haltPlayer()
        startFrame = 0
        lastKnownFrame = 0
        MainActor.assumeIsolated { onFinish?() }
    }

    /// Rewires player → EQ → mixer for a new sample rate or channel count.
    /// The EQ needs the same format on both sides, so changing one link at a
    /// time on a running engine raises an Objective-C exception. Stop the
    /// engine, take both links down, then rebuild them from the mixer back.
    /// `play()` starts the engine again.
    private func connect(format: AVAudioFormat?) {
        engine.stop()
        eq.removeTap(onBus: 0)
        engine.disconnectNodeOutput(player)
        engine.disconnectNodeOutput(eq)
        engine.connect(eq, to: engine.mainMixerNode, format: format)
        engine.connect(player, to: eq, format: format)
        connectedFormat = format
        installTap()
    }

    private func installTap() {
        let analyzer = analyzer
        eq.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            guard let levels = analyzer.process(buffer) else { return }
            DispatchQueue.main.async {
                guard let self, self.isPlaying else { return }
                MainActor.assumeIsolated { self.onSpectrum?(levels) }
            }
        }
    }

    /// The output device changed (headphones plugged in, sample rate switched).
    /// The engine has stopped itself; pick up again from where we were.
    private func recoverFromConfigurationChange() {
        guard let file else { return }
        let wasPlaying = isPlaying
        let frame = lastKnownFrame
        haltPlayer()
        startFrame = frame
        guard wasPlaying else { return }
        do {
            try engine.start()
            schedule(file, from: frame)
            player.play()
            isPlaying = true
        } catch {
            MainActor.assumeIsolated { onFinish?() }
        }
    }
}
