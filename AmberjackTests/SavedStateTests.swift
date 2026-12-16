import XCTest
@testable import Amberjack

final class SavedStateTests: XCTestCase {
    private func state(visualizerStyle: String?) -> SavedState {
        SavedState(
            tracks: [Track(url: URL(fileURLWithPath: "/music/1.mp3"))],
            currentID: nil, shuffle: false, repeatMode: .off, volume: 0.8,
            eqEnabled: true, preamp: 0, eqGains: [], showPlaylist: true,
            showEqualizer: false, showRemaining: false, skinID: "amber",
            visualizerStyle: visualizerStyle
        )
    }

    func testVisualizerStyleSurvivesARoundTrip() throws {
        let data = try JSONEncoder().encode(state(visualizerStyle: VisualizerStyle.wave.rawValue))
        let loaded = try JSONDecoder().decode(SavedState.self, from: data)
        XCTAssertEqual(VisualizerStyle.named(loaded.visualizerStyle), .wave)
    }

    /// State written before the visualizer styles existed has no such key.
    func testStateWithoutAVisualizerStyleStillLoads() throws {
        let data = try JSONEncoder().encode(state(visualizerStyle: "wave"))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "visualizerStyle")
        json.removeValue(forKey: "skinID")
        let old = try JSONSerialization.data(withJSONObject: json)

        let loaded = try JSONDecoder().decode(SavedState.self, from: old)
        XCTAssertNil(loaded.visualizerStyle)
        XCTAssertEqual(VisualizerStyle.named(loaded.visualizerStyle), .bars)
        XCTAssertEqual(loaded.tracks.count, 1)
    }

    func testUnknownVisualizerStyleFallsBackToBars() throws {
        let data = try JSONEncoder().encode(state(visualizerStyle: "plasma"))
        let loaded = try JSONDecoder().decode(SavedState.self, from: data)
        XCTAssertEqual(VisualizerStyle.named(loaded.visualizerStyle), .bars)
    }

    func testFolderOrderSurvivesARoundTrip() throws {
        var saved = state(visualizerStyle: nil)
        XCTAssertEqual(FolderOrder.named(saved.folderOrder), .filename)
        saved.folderOrder = FolderOrder.trackNumber.rawValue

        let data = try JSONEncoder().encode(saved)
        let loaded = try JSONDecoder().decode(SavedState.self, from: data)
        XCTAssertEqual(FolderOrder.named(loaded.folderOrder), .trackNumber)
    }

    /// State written before the folder order existed has no such key.
    func testStateWithoutAFolderOrderStillLoads() throws {
        let data = try JSONEncoder().encode(state(visualizerStyle: nil))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(json["folderOrder"])
        let loaded = try JSONDecoder().decode(SavedState.self, from: data)
        XCTAssertEqual(FolderOrder.named(loaded.folderOrder), .filename)
    }

    /// State written before named playlists existed has only one track list.
    func testStateWithoutPlaylistsBecomesOnePlaylist() throws {
        var old = state(visualizerStyle: nil)
        old.currentID = old.tracks[0].id
        let data = try JSONEncoder().encode(old)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(json["playlists"])

        let library = try JSONDecoder().decode(SavedState.self, from: data).library
        XCTAssertEqual(library.playlists.count, 1)
        XCTAssertEqual(library.active.name, PlaylistLibrary.defaultName)
        XCTAssertEqual(library.active.tracks, old.tracks)
        XCTAssertEqual(library.active.currentID, old.currentID)
    }

    func testPlaylistsSurviveARoundTrip() throws {
        let lists = [
            StoredPlaylist(name: "Morning", tracks: [Track(url: URL(fileURLWithPath: "/music/2.mp3"))]),
            StoredPlaylist(name: "Evening"),
        ]
        var saved = state(visualizerStyle: nil)
        saved.playlists = lists
        saved.activePlaylistID = lists[1].id

        let data = try JSONEncoder().encode(saved)
        let library = try JSONDecoder().decode(SavedState.self, from: data).library
        XCTAssertEqual(library.playlists, lists)
        XCTAssertEqual(library.activeID, lists[1].id)
    }
}
