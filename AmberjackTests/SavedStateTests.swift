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
}
