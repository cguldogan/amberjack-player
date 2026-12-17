import Foundation
import Testing
@testable import Amberjack

/// What is reported to macOS as playing, which decides whether the media keys
/// come to Amberjack. Nothing here touches the system's Now Playing centre:
/// the models report to a list instead.
@MainActor
@Suite struct NowPlayingTests {
    /// Collects what a model reports.
    private final class Reports {
        var all: [NowPlaying?] = []
        var last: NowPlaying? { all.last ?? nil }
    }

    nonisolated private static let sound = URL(fileURLWithPath: "/System/Library/Sounds/Submarine.aiff")
    nonisolated private static let hasSound = FileManager.default.fileExists(atPath: sound.path)

    private func track(_ name: String, artist: String? = nil, duration: TimeInterval? = nil) -> Track {
        Track(url: URL(fileURLWithPath: "/music/\(name).mp3"), artist: artist, duration: duration)
    }

    private func state(tracks: [Track] = [], currentID: Track.ID? = nil, shuffle: Bool = false) -> SavedState {
        SavedState(
            tracks: tracks, currentID: currentID, shuffle: shuffle, repeatMode: .off, volume: 0,
            eqEnabled: true, preamp: 0, eqGains: [], showPlaylist: true,
            showEqualizer: false, showRemaining: false
        )
    }

    private func model(_ saved: SavedState, reports: Reports) -> PlayerModel {
        PlayerModel(saved: saved, publishNowPlaying: { reports.all.append($0) })
    }

    // MARK: What is reported

    @Test func nothingIsReportedForAnEmptyPlaylist() {
        for state in [PlayerModel.PlaybackState.stopped, .playing, .paused] {
            #expect(NowPlaying.report(state: state, playlist: Playlist(), duration: 10, elapsed: 5) == nil)
        }
    }

    @Test func aStoppedPlayerReportsItsCurrentTrackAsPaused() {
        let (a, b) = (track("a"), track("b", artist: "Artist", duration: 200))
        let playlist = Playlist(tracks: [a, b], currentID: b.id)
        // The file is not loaded while stopped, so its length comes from the tags.
        let report = NowPlaying.report(state: .stopped, playlist: playlist, duration: 0, elapsed: 0)
        #expect(report == NowPlaying(title: "b", artist: "Artist", duration: 200, elapsed: 0, isPlaying: false))
    }

    @Test func aStoppedPlayerWithoutACurrentTrackReportsTheOnePlayWouldStart() {
        let tracks = [track("a"), track("b"), track("c")]
        let report = NowPlaying.report(state: .stopped, playlist: Playlist(tracks: tracks), duration: 0, elapsed: 0)
        #expect(report == NowPlaying(title: "a", artist: nil, duration: 0, elapsed: 0, isPlaying: false))

        var shuffled = Playlist(tracks: tracks, shuffle: true)
        let expected = NowPlaying.track(in: shuffled)
        #expect(shuffled.current == nil, "looking does not move the playlist")
        #expect(shuffled.advance() == expected)
    }

    @Test func playingAndPausedReportTheLoadedFilesTimes() {
        let a = track("a", duration: 200)
        let playlist = Playlist(tracks: [a], currentID: a.id)
        let playing = NowPlaying.report(state: .playing, playlist: playlist, duration: 180, elapsed: 42)
        #expect(playing == NowPlaying(title: "a", artist: nil, duration: 180, elapsed: 42, isPlaying: true))
        let paused = NowPlaying.report(state: .paused, playlist: playlist, duration: 180, elapsed: 42)
        #expect(paused == NowPlaying(title: "a", artist: nil, duration: 180, elapsed: 42, isPlaying: false))
    }

    // MARK: When the model reports

    @Test func aRestoredPlaylistIsReportedAtLaunch() {
        let tracks = [track("a"), track("b")]
        let reports = Reports()
        _ = model(state(tracks: tracks, currentID: tracks[1].id), reports: reports)
        #expect(reports.all == [NowPlaying(title: "b", artist: nil, duration: 0, elapsed: 0, isPlaying: false)])
    }

    @Test func anEmptyModelReportsNothingToPlay() {
        let reports = Reports()
        _ = model(state(), reports: reports)
        #expect(reports.all == [nil])
    }

    @Test func editingThePlaylistKeepsTheReportUpToDate() async throws {
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("AmberjackTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let file = scratch.appendingPathComponent("song.mp3")
        try Data().write(to: file)

        let reports = Reports()
        let model = model(state(), reports: reports)
        await model.add([file]).value
        #expect(reports.last?.title == "song")
        #expect(reports.last?.isPlaying == false)

        model.remove([model.playlist.tracks[0].id])
        #expect(reports.all.last == .some(nil))
    }

    @Test func reorderingReportsTheTrackThatIsNowFirst() {
        let reports = Reports()
        let model = model(state(tracks: [track("a"), track("b")]), reports: reports)
        #expect(reports.last?.title == "a")
        model.moveTracks(fromOffsets: [0], toOffset: 2)
        #expect(reports.last?.title == "b")
    }

    @Test func switchingPlaylistsReportsTheNewQueue() {
        let morning = StoredPlaylist(name: "Morning", tracks: [track("a")])
        let evening = StoredPlaylist(name: "Evening", tracks: [track("c")])
        var saved = state()
        saved.playlists = [morning, evening]
        saved.activePlaylistID = morning.id
        let reports = Reports()
        let model = model(saved, reports: reports)
        #expect(reports.last?.title == "a")

        model.switchPlaylist(to: evening.id)
        #expect(reports.last?.title == "c")
        model.clearPlaylist()
        #expect(reports.all.last == .some(nil))
    }

    /// The media keys call `togglePlayPause`, `play`, `pause` and `stop`.
    @Test(.enabled(if: hasSound)) func playStartsTheCurrentTrackFromStoppedAndStopStaysClaimed() async throws {
        let reports = Reports()
        let model = model(state(), reports: reports)
        await model.add([Self.sound]).value
        #expect(model.state == .stopped)

        model.togglePlayPause()
        try #require(model.state == .playing, "needs an audio output device")
        #expect(reports.last?.isPlaying == true)
        #expect((reports.last?.duration ?? 0) > 0.5)

        model.togglePlayPause()
        #expect(model.state == .paused)
        #expect(reports.last?.isPlaying == false)

        model.stop()
        #expect(model.state == .stopped)
        #expect(reports.last?.title == "Submarine")
        #expect(reports.last?.isPlaying == false)
        #expect(reports.last?.elapsed == 0)

        model.play()
        #expect(model.state == .playing)
        model.stop()
    }
}
