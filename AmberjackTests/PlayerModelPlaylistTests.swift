import Foundation
import Testing
@testable import Amberjack

/// The named playlists as the player model drives them: switching, creating,
/// deleting, importing, exporting and saving. Nothing is played, and each
/// model keeps its state in a temporary folder, not the user's.
@MainActor
@Suite struct PlayerModelPlaylistTests {
    /// A folder that is removed again when the test ends.
    private final class Scratch {
        let folder: URL

        init() throws {
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("AmberjackTests-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        func file(_ name: String, _ text: String = "") throws -> URL {
            let url = folder.appendingPathComponent(name)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        }
    }

    nonisolated private static let sound = URL(fileURLWithPath: "/System/Library/Sounds/Submarine.aiff")
    nonisolated private static let hasSound = FileManager.default.fileExists(atPath: sound.path)

    private func track(_ name: String) -> Track {
        Track(url: URL(fileURLWithPath: "/music/\(name).mp3"))
    }

    private func state(tracks: [Track] = [], currentID: Track.ID? = nil, playlists: [StoredPlaylist]? = nil, active: StoredPlaylist.ID? = nil) -> SavedState {
        SavedState(
            tracks: tracks, currentID: currentID, shuffle: false, repeatMode: .all, volume: 0,
            eqEnabled: true, preamp: 0, eqGains: [], showPlaylist: true,
            showEqualizer: false, showRemaining: false,
            playlists: playlists, activePlaylistID: active
        )
    }

    /// A model with two playlists, "Morning" (a, b; active, b current) and "Evening" (c).
    private func twoPlaylistModel(stateURL: URL? = nil) -> (model: PlayerModel, morning: StoredPlaylist, evening: StoredPlaylist) {
        let (a, b) = (track("a"), track("b"))
        let morning = StoredPlaylist(name: "Morning", tracks: [a, b], currentID: b.id)
        let evening = StoredPlaylist(name: "Evening", tracks: [track("c")])
        let model = PlayerModel(saved: state(playlists: [morning, evening], active: morning.id), stateURL: stateURL)
        return (model, morning, evening)
    }

    // MARK: Loading

    @Test func freshModelHasOneEmptyPlaylist() {
        let model = PlayerModel()
        #expect(model.library.playlists.map(\.name) == ["Playlist"])
        #expect(model.playlist.isEmpty)
        #expect(!model.library.canDelete)
    }

    @Test func stateFromBeforeNamedPlaylistsLoadsAsOnePlaylist() {
        let tracks = [track("a"), track("b")]
        let model = PlayerModel(saved: state(tracks: tracks, currentID: tracks[1].id))
        #expect(model.library.playlists.count == 1)
        #expect(model.library.active.name == "Playlist")
        #expect(model.playlist.tracks == tracks)
        #expect(model.playlist.currentID == tracks[1].id)
    }

    @Test func loadsTheActivePlaylistIntoTheQueue() {
        let (model, morning, _) = twoPlaylistModel()
        #expect(model.library.activeID == morning.id)
        #expect(model.playlist.tracks == morning.tracks)
        #expect(model.playlist.currentID == morning.currentID)
        #expect(model.playlist.repeatMode == .all)
    }

    // MARK: Switching

    @Test func switchingSwapsTheQueueAndKeepsEachPlaylistsTracks() {
        let (model, morning, evening) = twoPlaylistModel()
        model.toggleShuffle()
        model.moveTracks(fromOffsets: [0], toOffset: 2)
        let reordered = model.playlist.tracks

        model.switchPlaylist(to: evening.id)
        #expect(model.library.activeID == evening.id)
        #expect(model.playlist.tracks == evening.tracks)
        #expect(model.playlist.currentID == nil)
        #expect(model.state == .stopped)
        #expect(model.playlist.shuffle, "shuffle and repeat belong to the player, not the playlist")
        #expect(model.playlist.repeatMode == .all)
        #expect(model.library.playlists[0].tracks == reordered, "edits are kept when switching away")

        model.switchPlaylist(to: morning.id)
        #expect(model.playlist.tracks == reordered)
        #expect(model.playlist.currentID == morning.currentID)
    }

    @Test func switchingToTheActiveOrAnUnknownPlaylistChangesNothing() {
        let (model, morning, _) = twoPlaylistModel()
        model.switchPlaylist(to: morning.id)
        model.switchPlaylist(to: UUID())
        #expect(model.library.activeID == morning.id)
        #expect(model.playlist.tracks == morning.tracks)
    }

    @Test(.enabled(if: hasSound)) func switchingStopsPlayback() async throws {
        let model = PlayerModel(saved: state())
        await model.add([Self.sound]).value
        model.createPlaylist(named: "Other")
        let first = model.library.playlists[0].id
        model.switchPlaylist(to: first)

        model.play()
        try #require(model.state == .playing, "needs an audio output device")
        model.switchPlaylist(to: model.library.playlists[1].id)
        #expect(model.state == .stopped)
        #expect(model.duration == 0)
        #expect(model.formatInfo.isEmpty)
    }

    // MARK: Creating, renaming, deleting

    @Test func creatingSwitchesToANewEmptyPlaylist() {
        let (model, morning, _) = twoPlaylistModel()
        model.createPlaylist(named: "Morning")
        #expect(model.library.playlists.map(\.name) == ["Morning", "Evening", "Morning 2"])
        #expect(model.library.active.name == "Morning 2")
        #expect(model.playlist.isEmpty)
        #expect(model.library.playlists[0].tracks == morning.tracks)
    }

    @Test func renamingAppliesToTheActivePlaylist() {
        let (model, _, _) = twoPlaylistModel()
        model.renameActivePlaylist(to: " Dawn ")
        #expect(model.library.playlists.map(\.name) == ["Dawn", "Evening"])
        model.renameActivePlaylist(to: "evening")
        #expect(model.library.active.name == "evening 2")
    }

    @Test func removingTheActivePlaylistLoadsItsNeighbour() {
        let (model, _, evening) = twoPlaylistModel()
        model.removeActivePlaylist()
        #expect(model.library.playlists.map(\.name) == ["Evening"])
        #expect(model.library.activeID == evening.id)
        #expect(model.playlist.tracks == evening.tracks)

        model.removeActivePlaylist()
        #expect(model.library.playlists.count == 1, "the last playlist stays")
        #expect(model.playlist.tracks == evening.tracks)
    }

    // MARK: Importing

    @Test func importingMakesANewPlaylistNamedAfterTheFile() async throws {
        let scratch = try Scratch()
        let file = try scratch.file("Road Trip.m3u", "#EXTM3U\n#EXTINF:12,Band - Song\n/music/x.mp3\nsub/y.mp3\nhttp://example.com/stream\n")
        let (model, morning, _) = twoPlaylistModel()

        await model.importPlaylist(from: file)?.value
        #expect(model.library.playlists.map(\.name) == ["Morning", "Evening", "Road Trip"])
        #expect(model.library.active.name == "Road Trip")
        #expect(model.playlist.tracks.map(\.url.lastPathComponent) == ["x.mp3", "y.mp3"])
        #expect(model.playlist.tracks[0].displayTitle == "Band – Song")
        #expect(model.playlist.tracks[0].duration == 12)
        #expect(model.playlist.tracks[1].url.path.hasSuffix("/sub/y.mp3"))
        #expect(model.state == .stopped)
        #expect(model.library.playlists[0].tracks == morning.tracks)

        await model.importPlaylist(from: file)?.value
        #expect(model.library.active.name == "Road Trip 2")
    }

    @Test func importThatCannotBeReadOrIsEmptyReportsAndChangesNothing() throws {
        let scratch = try Scratch()
        let empty = try scratch.file("streams.m3u8", "#EXTM3U\nhttp://example.com/stream\n")
        let (model, morning, _) = twoPlaylistModel()
        var errors: [String] = []
        model.presentError = { message, _ in errors.append(message) }

        #expect(model.importPlaylist(from: empty) == nil)
        #expect(model.importPlaylist(from: scratch.folder.appendingPathComponent("missing.m3u")) == nil)
        #expect(errors == ["“streams.m3u8” could not be imported.", "“missing.m3u” could not be imported."])
        #expect(model.library.playlists.count == 2)
        #expect(model.library.activeID == morning.id)
        #expect(model.playlist.tracks == morning.tracks)
    }

    @Test(.enabled(if: hasSound)) func importedTracksGetTheirTagsRead() async throws {
        let scratch = try Scratch()
        let file = try scratch.file("sounds.m3u", "\(Self.sound.path)\n/nope/missing.mp3\n")
        let model = PlayerModel()
        await model.importPlaylist(from: file)?.value
        #expect((model.playlist.tracks[0].duration ?? 0) > 0.5)
        #expect(model.playlist.tracks[1].duration == nil)
    }

    @Test func addingRoutesPlaylistFilesToImportAndAudioToTheQueue() async throws {
        let scratch = try Scratch()
        let list = try scratch.file("Mix.M3U8", "/music/x.mp3\n")
        let audio = try scratch.file("tone.mp3")
        _ = try scratch.file("notes.txt")
        let (model, morning, _) = twoPlaylistModel()

        await model.add([audio, list, scratch.folder.appendingPathComponent("notes.txt")]).value
        #expect(model.library.playlists.map(\.name) == ["Morning", "Evening", "Mix"])
        #expect(model.library.active.name == "Mix")
        #expect(model.playlist.tracks.map(\.url.lastPathComponent) == ["x.mp3"])
        let names = model.library.playlists[0].tracks.map(\.url.lastPathComponent)
        #expect(names == morning.tracks.map(\.url.lastPathComponent) + ["tone.mp3"], "audio goes to the playlist that was active")
        #expect(model.state == .stopped)
    }

    @Test func playlistFilesInsideFoldersAreNotAddedAsTracks() throws {
        let scratch = try Scratch()
        _ = try scratch.file("inside.m3u", "/music/x.mp3\n")
        _ = try scratch.file("b.mp3")
        _ = try scratch.file("a.mp3")
        let found = PlayerModel.audioFiles(in: [scratch.folder])
        #expect(found.map(\.lastPathComponent) == ["a.mp3", "b.mp3"])
    }

    @Test(.enabled(if: hasSound)) func tracksAddedBeforeASwitchStayWithTheirPlaylist() async throws {
        let (model, morning, evening) = twoPlaylistModel()
        let adding = model.add([Self.sound])
        model.switchPlaylist(to: evening.id)
        await adding.value

        #expect(model.playlist.tracks == evening.tracks)
        let stored = try #require(model.library.playlists.first { $0.id == morning.id })
        #expect(stored.tracks.count == 3)
        #expect(stored.tracks.last?.url == Self.sound)
        #expect((stored.tracks.last?.duration ?? 0) > 0.5, "tags are read into the inactive playlist")
    }

    // MARK: Exporting and saving

    @Test func exportWritesTheActivePlaylistAndReadsBack() throws {
        let scratch = try Scratch()
        let (model, morning, _) = twoPlaylistModel()
        let file = scratch.folder.appendingPathComponent("out.m3u8")
        model.exportPlaylist(to: file)
        #expect(try PlaylistFile.read(file).map(\.url) == morning.tracks.map(\.url))
    }

    @Test func exportThatFailsIsReported() throws {
        let scratch = try Scratch()
        let (model, _, _) = twoPlaylistModel()
        var errors: [String] = []
        model.presentError = { message, _ in errors.append(message) }
        model.exportPlaylist(to: scratch.folder.appendingPathComponent("no/such/folder/out.m3u8"))
        #expect(errors == ["The playlist could not be exported."])
    }

    @Test func savedStateHoldsEveryPlaylistAndReloads() throws {
        let scratch = try Scratch()
        let stateURL = scratch.folder.appendingPathComponent("state.json")
        let (model, morning, evening) = twoPlaylistModel(stateURL: stateURL)
        model.switchPlaylist(to: evening.id)
        model.createPlaylist(named: "Night")
        model.switchPlaylist(to: evening.id)
        model.saveNow()

        let saved = try #require(SavedState.load(from: stateURL))
        #expect(saved.playlists?.map(\.name) == ["Morning", "Evening", "Night"])
        #expect(saved.activePlaylistID == evening.id)
        #expect(saved.tracks == evening.tracks, "older versions read the active playlist from here")
        #expect(saved.playlists?[0].tracks == morning.tracks)
        #expect(saved.playlists?[0].currentID == morning.currentID)

        let reloaded = PlayerModel(saved: saved)
        #expect(reloaded.library.active.name == "Evening")
        #expect(reloaded.playlist.tracks == evening.tracks)
    }

    @Test func modelWithoutAStateURLSavesNothing() {
        let (model, _, _) = twoPlaylistModel()
        model.saveNow()
        #expect(model.library.playlists.count == 2)
    }
}
