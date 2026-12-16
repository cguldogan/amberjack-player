import XCTest
@testable import Amberjack

final class VisualizerStyleTests: XCTestCase {
    func testDefaultIsBars() {
        XCTAssertEqual(VisualizerStyle.allCases.first, .bars)
        XCTAssertEqual(VisualizerStyle.named(nil), .bars)
        XCTAssertEqual(VisualizerStyle.named("no-such-style"), .bars)
    }

    func testLookupByRawValue() {
        XCTAssertEqual(VisualizerStyle.named("wave"), .wave)
    }

    func testNextVisitsEveryStyleAndWrapsRound() {
        var style = VisualizerStyle.bars
        var seen: [VisualizerStyle] = []
        for _ in VisualizerStyle.allCases {
            seen.append(style)
            style = style.next
        }
        XCTAssertEqual(seen, VisualizerStyle.allCases)
        XCTAssertEqual(style, .bars)
    }

    func testNamesAreUnique() {
        XCTAssertEqual(Set(VisualizerStyle.allCases.map(\.name)).count, VisualizerStyle.allCases.count)
    }
}
