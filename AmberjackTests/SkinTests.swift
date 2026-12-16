import XCTest
@testable import Amberjack

final class SkinTests: XCTestCase {
    func testIDsAreUnique() {
        XCTAssertEqual(Set(Skin.all.map(\.id)).count, Skin.all.count)
    }

    func testDefaultIsTheFirstSkin() {
        XCTAssertEqual(Skin.all.first, .amber)
    }

    func testLookupByID() {
        XCTAssertEqual(Skin.named("paper"), .paper)
    }

    func testMissingOrUnknownIDFallsBackToDefault() {
        XCTAssertEqual(Skin.named(nil), .amber)
        XCTAssertEqual(Skin.named("no-such-skin"), .amber)
    }
}
