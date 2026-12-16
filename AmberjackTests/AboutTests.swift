import AppKit
import XCTest
@testable import Amberjack

final class AboutTests: XCTestCase {
    func testWebsiteIsTheProjectPage() {
        XCTAssertEqual(About.website.scheme, "https")
        XCTAssertEqual(About.websiteLabel, "cguldogan.github.io/amberjack-player")
    }

    func testCreditsLinkTheWholeLabelToTheWebsite() {
        let credits = About.credits
        XCTAssertEqual(credits.string, About.websiteLabel)

        var range = NSRange()
        let link = credits.attribute(.link, at: 0, effectiveRange: &range) as? URL
        XCTAssertEqual(link, About.website)
        XCTAssertEqual(range, NSRange(location: 0, length: credits.length))
    }
}
