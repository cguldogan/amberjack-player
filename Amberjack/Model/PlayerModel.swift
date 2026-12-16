import AppKit
import AVFoundation
import MediaPlayer
import Observation
import os
import UniformTypeIdentifiers

/// The app's single source of truth: playlist, transport state and settings.
@MainActor
@Observable
final class PlayerModel {
    static let shared = PlayerModel()

    enum PlaybackState: Sendable {
        case stopped, playing, paused
    }

    private(set) var playlist: Playlist
    private(set) var state: PlaybackState = .stopped
    private(set) var elapsed: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var levels = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private(set) var formatInfo = ""
    /// Tracks that failed to open, shown dimmed in the playlist.
    private(set) var unplayable: Set<Track.ID> = []

    var volume: Float {
        didSet { engine.volume = volume; scheduleSave() }
    }
    var eqEnabled: Bool {
        didSet { engine.eqEnabled = eqEnabled; scheduleSave() }
    }
    var preamp: Float {
        didSet { engine.preamp = preamp; scheduleSave() }
    }
    var eqGains: [Float] {
        didSet { applyGains(); scheduleSave() }
    }
    var showPlaylist: Bool { didSet { scheduleSave() } }
    var showEqualizer: Bool { didSet { scheduleSave() } }
    var showRemaining: Bool { didSet { scheduleSave() } }
    /// The id of the chosen colour skin.
    var skinID: String { didSet { scheduleSave() } }
    var skin: Skin { Skin.named(skinID) }
    /// How the spectrum is drawn. Clicking the spectrum steps through the styles.
    var visualizerStyle: VisualizerStyle { didSet { scheduleSave() } }

    @ObservationIgnored private let engine = AudioEngine()
    @ObservationIgnored private var targetLevels = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "io.github.cguldogan.Amberjack", category: "player")

    private init() {
        let saved = SavedState.load()
        playlist = Playlist(
            tracks: saved?.tracks ?? [],
            currentID: saved?.currentID,
            shuffle: saved?.shuffle ?? false,
            repeatMode: saved?.repeatMode ?? .off
        )
        volume = saved?.volume ?? 0.8
        eqEnabled = saved?.eqEnabled ?? true
        preamp = saved?.preamp ?? 0
        let gains = saved?.eqGains ?? []
        eqGains = gains.count == AudioEngine.eqFrequencies.count
            ? gains : [Float](repeating: 0, count: AudioEngine.eqFrequencies.count)
        showPlaylist = saved?.showPlaylist ?? true
        showEqualizer = saved?.showEqualizer ?? false
        showRemaining = saved?.showRemaining ?? false
        skinID = Skin.named(saved?.skinID).id
        visualizerStyle = VisualizerStyle.named(saved?.visualizerStyle)

        engine.volume = volume
        engine.eqEnabled = eqEnabled
        engine.preamp = preamp
        applyGains()
        engine.onFinish = { [weak self] in self?.trackFinished() }
        engine.onSpectrum = { [weak self] levels in self?.targetLevels = levels }
        RemoteCommands.register()
    }

    // MARK: Transport

    func play(_ id: Track.ID) {
        guard playlist.select(id) != nil else { return }
        startCurrent()
    }

    func play() {
        switch state {
        case .playing:
            return
        case .paused:
            resume()
        case .stopped:
            if playlist.current == nil { playlist.advance() }
            startCurrent()
        }
    }

    func pause() {
        guard state == .playing else { return }
        engine.pause()
        elapsed = engine.currentTime
        setState(.paused)
    }

    func togglePlayPause() {
        if state == .playing { pause() } else { play() }
    }

    func stop() {
        engine.stop()
        elapsed = 0
        setState(.stopped)
    }

    func next() {
        guard playlist.advance(.manual) != nil else { return }
        startCurrent()
    }

    /// Restarts the current track when more than a few seconds in, like most
    /// players do; otherwise goes to the previous track.
    func previous() {
        if state != .stopped, elapsed > 3 {
            seek(to: 0)
        } else if playlist.retreat() != nil {
            startCurrent()
        }
    }

    func seek(to seconds: TimeInterval) {
        guard state != .stopped, duration > 0 else { return }
        let target = min(max(seconds, 0), duration)
        engine.seek(to: target)
        elapsed = target
        updateNowPlaying()
    }

    func seek(by delta: TimeInterval) {
        seek(to: elapsed + delta)
    }

    func adjustVolume(by delta: Float) {
        volume = min(max(volume + delta, 0), 1)
    }

    func toggleShuffle() {
        playlist.shuffle.toggle()
        scheduleSave()
    }

    func cycleRepeat() {
        playlist.repeatMode = playlist.repeatMode.next
        scheduleSave()
    }

    func resetEqualizer() {
        preamp = 0
        eqGains = [Float](repeating: 0, count: AudioEngine.eqFrequencies.count)
    }

    // MARK: Playlist editing

    /// Adds audio files, and the audio files inside any folders, to the playlist.
    func add(_ urls: [URL], playFirst: Bool = false) {
        Task {
            let files = await Task.detached { Self.audioFiles(in: urls) }.value
            guard !files.isEmpty else { return }
            let tracks = files.map { Track(url: $0) }
            playlist.append(tracks)
            if playFirst, let first = tracks.first { play(first.id) }
            scheduleSave()
            for track in tracks {
                let tags = await Self.readTags(track.url)
                playlist.update(id: track.id, title: tags.title, artist: tags.artist, duration: tags.duration)
                if track.id == playlist.currentID { updateNowPlaying() }
            }
            scheduleSave()
        }
    }

    func openFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.audio, .folder]
        panel.message = "Choose audio files or folders to add to the playlist"
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        add(panel.urls, playFirst: state != .playing)
    }

    func remove(_ ids: Set<Track.ID>) {
        guard !ids.isEmpty else { return }
        let removingCurrent = playlist.currentID.map(ids.contains) ?? false
        playlist.remove(ids: ids)
        unplayable.subtract(ids)
        if removingCurrent { stop(); duration = 0; formatInfo = "" }
        scheduleSave()
    }

    func clearPlaylist() {
        stop()
        playlist.clear()
        unplayable = []
        duration = 0
        formatInfo = ""
        updateNowPlaying()
        scheduleSave()
    }

    func moveTracks(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        playlist.move(fromOffsets: offsets, toOffset: destination)
        scheduleSave()
    }

    // MARK: Playback internals

    private func startCurrent() {
        // Skip over files that will not open, but never loop forever.
        for _ in 0..<max(playlist.count, 1) {
            guard let track = playlist.current else { break }
            let info: AudioEngine.FileInfo
            do {
                info = try engine.load(track.url)
            } catch {
                log.error("Cannot open \(track.url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
                unplayable.insert(track.id)
                if playlist.advance(.manual) == nil { break }
                continue
            }
            duration = info.duration
            elapsed = 0
            formatInfo = Self.describe(track.url, info)
            unplayable.remove(track.id)
            playlist.update(id: track.id, title: nil, artist: nil, duration: info.duration)
            do {
                try engine.play()
            } catch {
                // The output device would not start. That is not the file's
                // fault, so stop here instead of skipping through the playlist.
                log.error("Cannot start audio output: \(error.localizedDescription, privacy: .public)")
                stop()
                return
            }
            log.notice("Playing \(track.url.lastPathComponent, privacy: .public)")
            setState(.playing)
            scheduleSave()
            return
        }
        duration = 0
        formatInfo = ""
        stop()
    }

    private func resume() {
        do {
            try engine.play()
            setState(.playing)
        } catch {
            log.error("Cannot resume: \(error.localizedDescription, privacy: .public)")
            stop()
        }
    }

    private func trackFinished() {
        log.notice("Track finished")
        if playlist.advance(.auto) != nil {
            startCurrent()
        } else {
            stop()
        }
    }

    private func setState(_ newState: PlaybackState) {
        state = newState
        if newState == .playing {
            startTimer()
        } else {
            timer?.invalidate()
            timer = nil
            targetLevels = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
            levels = targetLevels
        }
        updateNowPlaying()
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let time = engine.currentTime
        if abs(time - elapsed) >= 0.05 { elapsed = time }
        // Bars jump up at once and fall back smoothly.
        var next = levels
        for index in next.indices {
            next[index] = max(targetLevels[index], next[index] - 0.035)
        }
        if next != levels { levels = next }
    }

    private func applyGains() {
        for (band, gain) in eqGains.enumerated() {
            engine.setGain(gain, band: band)
        }
    }

    // MARK: Now Playing

    private func updateNowPlaying() {
        let center = MPNowPlayingInfoCenter.default()
        guard let track = playlist.current, state != .stopped else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: state == .playing ? 1.0 : 0.0,
        ]
        if let artist = track.artist { info[MPMediaItemPropertyArtist] = artist }
        center.nowPlayingInfo = info
        center.playbackState = state == .playing ? .playing : .paused
    }

    // MARK: Persistence

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        SavedState(
            tracks: playlist.tracks,
            currentID: playlist.currentID,
            shuffle: playlist.shuffle,
            repeatMode: playlist.repeatMode,
            volume: volume,
            eqEnabled: eqEnabled,
            preamp: preamp,
            eqGains: eqGains,
            showPlaylist: showPlaylist,
            showEqualizer: showEqualizer,
            showRemaining: showRemaining,
            skinID: skinID,
            visualizerStyle: visualizerStyle.rawValue
        ).save()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    // MARK: File helpers

    nonisolated static func audioFiles(in urls: [URL]) -> [URL] {
        let fileManager = FileManager.default
        var result: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                let enumerator = fileManager.enumerator(
                    at: url, includingPropertiesForKeys: [.contentTypeKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                )
                var found: [URL] = []
                while let file = enumerator?.nextObject() as? URL {
                    if isAudio(file) { found.append(file) }
                }
                result += found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            } else if isAudio(url) {
                result.append(url)
            }
        }
        return result
    }

    nonisolated private static func isAudio(_ url: URL) -> Bool {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            ?? UTType(filenameExtension: url.pathExtension)
        return type?.conforms(to: .audio) ?? false
    }

    nonisolated private static func readTags(_ url: URL) async -> (title: String?, artist: String?, duration: TimeInterval?) {
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration))?.seconds
        let items = (try? await asset.load(.commonMetadata)) ?? []
        func value(_ identifier: AVMetadataIdentifier) async -> String? {
            guard let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: identifier).first else {
                return nil
            }
            return try? await item.load(.stringValue)
        }
        return (await value(.commonIdentifierTitle), await value(.commonIdentifierArtist), duration)
    }

    nonisolated private static func describe(_ url: URL, _ info: AudioEngine.FileInfo) -> String {
        let kilohertz = info.sampleRate / 1000
        let rate = kilohertz == kilohertz.rounded() ? String(format: "%.0f kHz", kilohertz) : String(format: "%.1f kHz", kilohertz)
        let channels = switch info.channelCount {
        case 1: "Mono"
        case 2: "Stereo"
        default: "\(info.channelCount) ch"
        }
        return [url.pathExtension.uppercased(), rate, channels].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// What is kept between launches, as JSON in Application Support.
struct SavedState: Codable {
    var tracks: [Track]
    var currentID: Track.ID?
    var shuffle: Bool
    var repeatMode: RepeatMode
    var volume: Float
    var eqEnabled: Bool
    var preamp: Float
    var eqGains: [Float]
    var showPlaylist: Bool
    var showEqualizer: Bool
    var showRemaining: Bool
    /// Optional so that state saved before skins existed still loads.
    var skinID: String?
    /// Optional for the same reason; a raw value of `VisualizerStyle`.
    var visualizerStyle: String?

    private static var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Amberjack", isDirectory: true)
            .appendingPathComponent("state.json")
    }

    static func load() -> SavedState? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(SavedState.self, from: data)
    }

    func save() {
        guard let fileURL = Self.fileURL, let data = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

/// Media keys, Control Center and headphone buttons.
private enum RemoteCommands {
    // Registered outside the main actor on purpose: the handlers are plain
    // closures that hop to the main actor themselves.
    nonisolated static func register() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { _ in run { $0.play() } }
        center.pauseCommand.addTarget { _ in run { $0.pause() } }
        center.togglePlayPauseCommand.addTarget { _ in run { $0.togglePlayPause() } }
        center.stopCommand.addTarget { _ in run { $0.stop() } }
        center.nextTrackCommand.addTarget { _ in run { $0.next() } }
        center.previousTrackCommand.addTarget { _ in run { $0.previous() } }
        center.changePlaybackPositionCommand.addTarget { event in
            guard let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else {
                return .commandFailed
            }
            return run { $0.seek(to: position) }
        }
    }

    nonisolated private static func run(_ action: @escaping @MainActor @Sendable (PlayerModel) -> Void) -> MPRemoteCommandHandlerStatus {
        Task { @MainActor in action(PlayerModel.shared) }
        return .success
    }
}
