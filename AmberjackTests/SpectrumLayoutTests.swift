import SwiftUI
import XCTest
@testable import Amberjack

final class SpectrumLayoutTests: XCTestCase {
    func testRowCountForTheDisplayHeight() {
        XCTAssertEqual(SpectrumLayout.rowCount(height: 34), 7)
        XCTAssertEqual(SpectrumLayout.rowCount(height: 3), 1)
        XCTAssertEqual(SpectrumLayout.rowCount(height: 0), 0)
    }

    func testLitRowsFollowTheLevel() {
        XCTAssertEqual(SpectrumLayout.litRows(level: 0, rows: 7), 0)
        XCTAssertEqual(SpectrumLayout.litRows(level: 0.5, rows: 8), 4)
        XCTAssertEqual(SpectrumLayout.litRows(level: 1, rows: 7), 7)
    }

    func testLitRowsClampLevelsOutsideTheRange() {
        XCTAssertEqual(SpectrumLayout.litRows(level: -0.4, rows: 7), 0)
        XCTAssertEqual(SpectrumLayout.litRows(level: 2.5, rows: 7), 7)
    }

    func testMirrorIsDarkAtSilence() {
        for row in 0..<7 {
            XCTAssertFalse(SpectrumLayout.isMirrorLit(row: row, level: 0, rows: 7))
        }
    }

    func testMirrorLightsOnlyTheMiddleForAQuietBand() {
        let lit = (0..<7).filter { SpectrumLayout.isMirrorLit(row: $0, level: 0.05, rows: 7) }
        XCTAssertEqual(lit, [3])
    }

    func testMirrorIsSymmetricAndFullAtTheTop() {
        for level: Float in [0.2, 0.5, 0.8, 1] {
            let lit = (0..<7).map { SpectrumLayout.isMirrorLit(row: $0, level: level, rows: 7) }
            XCTAssertEqual(lit, lit.reversed(), "level \(level)")
        }
        XCTAssertTrue((0..<7).allSatisfy { SpectrumLayout.isMirrorLit(row: $0, level: 1, rows: 7) })
    }

    func testSegmentsFillTheWidthAndStackUpwards() {
        let size = CGSize(width: 396, height: 34)
        let first = SpectrumLayout.segment(band: 0, row: 0, bands: 24, size: size)
        let last = SpectrumLayout.segment(band: 23, row: 0, bands: 24, size: size)
        XCTAssertEqual(first.minX, 0, accuracy: 0.001)
        XCTAssertEqual(last.maxX, size.width, accuracy: 0.001)
        XCTAssertEqual(first.maxY, size.height, accuracy: 0.001)

        let above = SpectrumLayout.segment(band: 0, row: 1, bands: 24, size: size)
        XCTAssertEqual(first.minY - above.maxY, SpectrumLayout.segmentGap, accuracy: 0.001)

        let top = SpectrumLayout.segment(band: 0, row: SpectrumLayout.rowCount(height: 34) - 1, bands: 24, size: size)
        XCTAssertGreaterThanOrEqual(top.minY, 0)
    }

    func testCurvePointsSpanTheWidthAndStayInside() {
        let size = CGSize(width: 200, height: 34)
        let points = SpectrumLayout.curvePoints(levels: [0, 1, 0.5, 3, -1], size: size)
        XCTAssertEqual(points.count, 5)
        XCTAssertEqual(points.first?.x, 0)
        XCTAssertEqual(points.last?.x ?? 0, 200, accuracy: 0.001)
        XCTAssertEqual(points[0].y, 33, accuracy: 0.001)
        XCTAssertEqual(points[1].y, 1, accuracy: 0.001)
        XCTAssertEqual(points[2].y, 17, accuracy: 0.001)
        // Out-of-range levels are clamped rather than drawn outside the view.
        XCTAssertEqual(points[3].y, 1, accuracy: 0.001)
        XCTAssertEqual(points[4].y, 33, accuracy: 0.001)
    }

    func testCurvePointsForOneOrNoBands() {
        let size = CGSize(width: 200, height: 34)
        XCTAssertTrue(SpectrumLayout.curvePoints(levels: [], size: size).isEmpty)
        XCTAssertEqual(SpectrumLayout.curvePoints(levels: [1], size: size), [CGPoint(x: 0, y: 1)])
    }

    /// Every style must draw any input without trapping.
    @MainActor func testEveryStyleRendersEdgeCases() {
        let inputs: [[Float]] = [
            [],
            [0.7],
            [Float](repeating: 0, count: 24),
            [Float](repeating: 1, count: 24),
            (0..<24).map { Float($0) / 23 },
        ]
        for style in VisualizerStyle.allCases {
            for levels in inputs {
                let view = SpectrumView(levels: levels, style: style).frame(width: 396, height: 34)
                XCTAssertNotNil(ImageRenderer(content: view).cgImage, "\(style.name), \(levels.count) bands")
            }
        }
    }
}
