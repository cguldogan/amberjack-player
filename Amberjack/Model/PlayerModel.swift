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
    static let shared: PlayerModel = {
        RemoteCommands.register()
        return PlayerModel(
            saved: SavedState.load(from: SavedState.defaultURL), stateURL: SavedState.defaultURL,
            publishNowPlaying: SystemNowPlaying.publish
        )
    }()

    enum PlaybackState: Sendable {
        case stopped, playing, paused
    }

    /// The queue being played: the tracks of the active named playlist.
    private(set) var playlist: Playlist {
        // Adding, removing, reordering and tag reading can all change the
        // track that Play would start.
        didSet {
            if NowPlaying.track(in: playlist) != NowPlaying.track(in: oldValue) { updateNowPlaying() }
        }
    }
    /// The named playlists. The active one's tracks are in `playlist` and are
    /// copied back here when it is saved or another playlist is chosen.
    private(set) var library: PlaylistLibrary
    private(set) var state: PlaybackState = .stopped
    private(set) var elapsed: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    /// The spectrum levels, 0...1 per band. Not observed: they change thirty
    /// times a second, and the view that draws them is told through
    /// `onLevels` so that SwiftUI does not redo the window each time.
    @ObservationIgnored private(set) var levels = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount) {
        didSet { if levels != oldValue { onLevels?(levels) } }
    }
    /// Called with the levels whenever they change.
    @ObservationIgnored var onLevels: (@MainActor ([Float]) -> Void)?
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
    /// The order the files of an added folder are put in: by file name or by
    /// the track numbers in their tags.
    var folderOrder: FolderOrder { didSet { scheduleSave() } }

    @ObservationIgnored private let engine = AudioEngine()
    @ObservationIgnored private var targetLevels = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
    @ObservationIgnored private var timer: Timer?
    /// Whether any of the window can be seen. While it cannot, the spectrum
    /// is not worked out and the time is only published once a second, so
    /// that playing in the background costs next to nothing.
    @ObservationIgnored var isWindowVisible = true {
        didSet {
            guard isWindowVisible != oldValue, state == .playing else { return }
            if isWindowVisible { elapsed = engine.currentTime } else { levels = Self.silence }
        }
    }
    private static let silence = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "io.github.cguldogan.Amberjack", category: "player")

    /// Where the state is saved. Nil keeps everything in memory.
    @ObservationIgnored private let stateURL: URL?
    /// Shows a problem to the user. Replaceable, so that tests are not held up
    /// by an alert.
    @ObservationIgnored var presentError: @MainActor (_ message: String, _ detail: String) -> Void = PlayerModel.showError
    /// Tells macOS what is playing; nil means nothing to play.
    @ObservationIgnored private let publishNowPlaying: @MainActor (NowPlaying?) -> Void

    /// The app uses `shared`. Tests make their own, with state that is not
    /// the user's, and which report what is playing to nobody unless they
    /// ask for it.
    init(
        saved: SavedState? = nil, stateURL: URL? = nil,
        publishNowPlaying: @escaping @MainActor (NowPlaying?) -> Void = { _ in }
    ) {
        self.stateURL = stateURL
        self.publishNowPlaying = publishNowPlaying
        let library = saved?.library ?? PlaylistLibrary()
        self.library = library
        playlist = Playlist(
            tracks: library.active.tracks,
            currentID: library.active.currentID,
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
        folderOrder = FolderOrder.named(saved?.folderOrder)

        engine.volume = volume
        engine.eqEnabled = eqEnabled
        engine.preamp = preamp
        applyGains()
        engine.onFinish = { [weak self] in self?.trackFinished() }
        engine.onSpectrum = { [weak self] levels in self?.targetLevels = levels }
        // A restored playlist is something to play, so the media keys are
        // claimed from the start and not only after the first play.
        updateNowPlaying()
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
        // The published time can be a little behind while playing.
        seek(to: (state == .playing ? engine.currentTime : elapsed) + delta)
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
    /// The files of a folder go in the order chosen as `folderOrder`.
    /// Playlist files (`.m3u`, `.m3u8`) among them are imported as new
    /// playlists instead.
    /// Returns the task doing the work, which ends once the tags are read.
    @discardableResult
    func add(_ urls: [URL], playFirst: Bool = false) -> Task<Void, Never> {
        let playlistFiles = urls.filter(PlaylistFile.isPlaylist)
        let others = urls.filter { !PlaylistFile.isPlaylist($0) }
        // The tracks belong to the playlist that was active when they were
        // added, even if another one is chosen while the files are scanned.
        let target = library.activeID
        let order = folderOrder
        return Task {
            let files = await Task.detached { await Self.audioFiles(in: others, order: order) }.value
            let tracks = files.map { Track(url: $0) }
            if !tracks.isEmpty {
                if target == library.activeID {
                    playlist.append(tracks)
                    if playFirst, playlistFiles.isEmpty, let first = tracks.first { play(first.id) }
                } else {
                    library.append(tracks, to: target)
                }
                scheduleSave()
            }
            var imports: [Task<Void, Never>] = []
            for (index, file) in playlistFiles.enumerated() {
                if let task = importPlaylist(from: file, play: playFirst && index == playlistFiles.count - 1) {
                    imports.append(task)
                }
            }
            await readTags(for: tracks, in: target)
            for task in imports { await task.value }
        }
    }

    /// Reads the tags of the given tracks into the playlist they are in.
    private func readTags(for tracks: [Track], in target: StoredPlaylist.ID) async {
        for track in tracks {
            // Skip files that are not there, such as playlist entries for a
            // drive that is not connected.
            guard FileManager.default.fileExists(atPath: track.url.path) else { continue }
            let tags = await Self.readTags(track.url)
            if target == library.activeID {
                playlist.update(id: track.id, title: tags.title, artist: tags.artist, duration: tags.duration)
            } else {
                library.updateTrack(track.id, in: target, title: tags.title, artist: tags.artist, duration: tags.duration)
            }
        }
        if !tracks.isEmpty { scheduleSave() }
    }

    func openFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.audio, .folder, .m3uPlaylist]
        panel.message = "Choose audio files, folders or playlist files to add"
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

    // MARK: Named playlists

    /// Makes another playlist the one shown and played. Playback stops, since
    /// the track that was playing is not in the new queue.
    func switchPlaylist(to id: StoredPlaylist.ID) {
        guard id != library.activeID else { return }
        storeActivePlaylist()
        guard library.activate(id) != nil else { return }
        loadActivePlaylist()
    }

    /// Asks for a name and starts a new, empty playlist.
    func newPlaylist() {
        guard let name = Self.askForName(
            title: "New Playlist", button: "Create",
            suggestion: library.uniqueName(PlaylistLibrary.defaultName)
        ) else { return }
        createPlaylist(named: name)
    }

    /// Starts a new, empty playlist and switches to it.
    func createPlaylist(named name: String) {
        storeActivePlaylist()
        let created = library.add(name: name)
        library.activate(created.id)
        loadActivePlaylist()
    }

    func renameActivePlaylist() {
        let active = library.active
        guard let name = Self.askForName(
            title: "Rename “\(active.name)”", button: "Rename", suggestion: active.name
        ) else { return }
        renameActivePlaylist(to: name)
    }

    func renameActivePlaylist(to name: String) {
        library.rename(library.activeID, to: name)
        scheduleSave()
    }

    /// Deletes the active playlist, after asking when it has tracks in it.
    /// The audio files themselves are never touched.
    func deleteActivePlaylist() {
        guard library.canDelete else { return }
        let active = library.active
        if !playlist.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Delete the playlist “\(active.name)”?"
            alert.informativeText = "The audio files stay where they are."
            alert.addButton(withTitle: "Delete").hasDestructiveAction = true
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        removeActivePlaylist()
    }

    /// Deletes the active playlist without asking, and switches to its
    /// neighbour. Does nothing when it is the only playlist.
    func removeActivePlaylist() {
        guard library.remove(library.activeID) else { return }
        loadActivePlaylist()
    }

    /// Asks for `.m3u` / `.m3u8` files and imports each as a new playlist.
    func importPlaylists() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.m3uPlaylist]
        panel.message = "Choose playlist files to import"
        panel.prompt = "Import"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { importPlaylist(from: url) }
    }

    /// Imports a playlist file as a new playlist named after the file, and
    /// switches to it. Returns the task reading the tracks' tags, or nil when
    /// the file could not be imported.
    @discardableResult
    func importPlaylist(from url: URL, play: Bool = false) -> Task<Void, Never>? {
        let tracks: [Track]
        do {
            tracks = try PlaylistFile.read(url)
        } catch {
            log.error("Cannot read \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            presentError("“\(url.lastPathComponent)” could not be imported.", error.localizedDescription)
            return nil
        }
        guard !tracks.isEmpty else {
            presentError(
                "“\(url.lastPathComponent)” could not be imported.",
                "It does not list any audio files. Web streams are not supported."
            )
            return nil
        }
        storeActivePlaylist()
        let imported = library.add(name: url.deletingPathExtension().lastPathComponent, tracks: tracks)
        library.activate(imported.id)
        loadActivePlaylist()
        if play { self.play() }
        return Task { await readTags(for: tracks, in: imported.id) }
    }

    /// Asks where to save and writes the active playlist as an `.m3u8` file.
    func exportPlaylist() {
        guard !playlist.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.m3uPlaylist]
        panel.nameFieldStringValue = library.active.name.replacing("/", with: "-") + ".m3u8"
        panel.message = "Export the playlist as an M3U file"
        panel.prompt = "Export"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exportPlaylist(to: url)
    }

    /// Writes the active playlist as an M3U file.
    func exportPlaylist(to url: URL) {
        do {
            try PlaylistFile.write(playlist.tracks, to: url)
        } catch {
            log.error("Cannot write \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            presentError("The playlist could not be exported.", error.localizedDescription)
        }
    }

    private func storeActivePlaylist() {
        library.store(tracks: playlist.tracks, currentID: playlist.currentID)
    }

    /// Puts the library's active playlist into the queue, replacing what was there.
    private func loadActivePlaylist() {
        stop()
        let active = library.active
        playlist = Playlist(
            tracks: active.tracks, currentID: active.currentID,
            shuffle: playlist.shuffle, repeatMode: playlist.repeatMode
        )
        unplayable = []
        duration = 0
        formatInfo = ""
        scheduleSave()
    }

    private static func askForName(title: String, button: String, suggestion: String) -> String? {
        let field = NSTextField(string: suggestion)
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        field.placeholderString = "Name"
        let alert = NSAlert()
        alert.messageText = title
        alert.accessoryView = field
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    private static func showError(_ message: String, _ detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = detail
        alert.runModal()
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
        if PlaybackClock.shouldPublish(time, after: elapsed, isVisible: isWindowVisible) { elapsed = time }
        guard isWindowVisible else { return }
        // Bars jump up at once and fall back smoothly.
        var next = levels
        for index in next.indices {
            next[index] = max(targetLevels[index], next[index] - 0.035)
        }
        levels = next
    }

    private func applyGains() {
        for (band, gain) in eqGains.enumerated() {
            engine.setGain(gain, band: band)
        }
    }

    // MARK: Now Playing

    private func updateNowPlaying() {
        publishNowPlaying(NowPlaying.report(state: state, playlist: playlist, duration: duration, elapsed: elapsed))
    }

    // MARK: Persistence

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        storeActivePlaylist()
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
            visualizerStyle: visualizerStyle.rawValue,
            playlists: library.playlists,
            activePlaylistID: library.activeID,
            folderOrder: folderOrder.rawValue
        ).save(to: stateURL)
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

    /// The audio files among the given files and inside the given folders,
    /// each folder's files in file name order.
    nonisolated static func audioFiles(in urls: [URL]) -> [URL] {
        urls.flatMap { audioFiles(at: $0).files }
    }

    /// The same, with each folder's files in the given order. Files given
    /// singly stay where they were put.
    nonisolated static func audioFiles(
        in urls: [URL], order: FolderOrder,
        position: @escaping @Sendable (URL) async -> TrackPosition = { await TrackPosition.read($0) }
    ) async -> [URL] {
        var result: [URL] = []
        for url in urls {
            let found = audioFiles(at: url)
            result += found.isFolder ? await order.arrange(found.files, position: position) : found.files
        }
        return result
    }

    /// The file itself when it is audio, or the audio files inside the folder
    /// in file name order.
    nonisolated private static func audioFiles(at url: URL) -> (files: [URL], isFolder: Bool) {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return ([], false) }
        guard isDirectory.boolValue else { return (isAudio(url) ? [url] : [], false) }
        let enumerator = fileManager.enumerator(
            at: url, includingPropertiesForKeys: [.contentTypeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        )
        var found: [URL] = []
        while let file = enumerator?.nextObject() as? URL {
            if isAudio(file) { found.append(file) }
        }
        return (found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }, true)
    }

    nonisolated private static func isAudio(_ url: URL) -> Bool {
        if PlaylistFile.isPlaylist(url) { return false }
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
    /// Every named playlist, the active one included. Optional because state
    /// saved before named playlists existed has only `tracks` and `currentID`,
    /// which are still written, as a copy of the active playlist, so that an
    /// older Amberjack can read the file.
    var playlists: [StoredPlaylist]? = nil
    var activePlaylistID: StoredPlaylist.ID? = nil
    /// A raw value of `FolderOrder`. Optional so that older state still loads.
    var folderOrder: String? = nil

    /// The named playlists. Older state becomes a single playlist.
    var library: PlaylistLibrary {
        guard let playlists, !playlists.isEmpty else {
            return PlaylistLibrary(playlists: [
                StoredPlaylist(name: PlaylistLibrary.defaultName, tracks: tracks, currentID: currentID)
            ])
        }
        return PlaylistLibrary(playlists: playlists, activeID: activePlaylistID)
    }

    static var defaultURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Amberjack", isDirectory: true)
            .appendingPathComponent("state.json")
    }

    static func load(from fileURL: URL?) -> SavedState? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(SavedState.self, from: data)
    }

    func save(to fileURL: URL?) {
        guard let fileURL, let data = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

/// When the playing time is worth publishing again. Every view that shows it
/// is worked out again each time, so it is published no more often than the
/// eye can tell: when the clock's second changes, and a few times a second in
/// between for the seek bar.
enum PlaybackClock {
    static func shouldPublish(_ time: TimeInterval, after published: TimeInterval, isVisible: Bool) -> Bool {
        if time.rounded(.down) != published.rounded(.down) { return true }
        return isVisible && abs(time - published) >= 0.25
    }
}

/// The system's Now Playing centre, which decides where the media keys go.
private enum SystemNowPlaying {
    /// Whether playing has been reported since launch.
    @MainActor private static var hasReportedPlaying = false
    /// The state last asked for.
    @MainActor private static var wanted = MPNowPlayingPlaybackState.stopped

    @MainActor
    static func publish(_ nowPlaying: NowPlaying?) {
        let center = MPNowPlayingInfoCenter.default()
        guard let nowPlaying else {
            wanted = .stopped
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: nowPlaying.title,
            MPMediaItemPropertyPlaybackDuration: nowPlaying.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: nowPlaying.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: nowPlaying.isPlaying ? 1.0 : 0.0,
        ]
        if let artist = nowPlaying.artist { info[MPMediaItemPropertyArtist] = artist }
        center.nowPlayingInfo = info
        wanted = nowPlaying.isPlaying ? .playing : .paused
        if wanted == .paused, !hasReportedPlaying {
            // macOS only sends the media keys to an app that has reported
            // playing at least once since it was opened; one that reports
            // paused from the start leaves the Play key with Music. So report
            // playing for a moment, with no sound, and then what is wanted.
            hasReportedPlaying = true
            center.playbackState = .playing
            DispatchQueue.main.async { center.playbackState = wanted }
            return
        }
        hasReportedPlaying = hasReportedPlaying || nowPlaying.isPlaying
        center.playbackState = wanted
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
