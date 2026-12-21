import CoreGraphics
import Foundation
import Testing
@testable import Amberjack

/// The things that keep playback cheap: the playing time is published only
/// as often as it can be seen to change, and the spectrum is drawn by a
/// painter that does not need SwiftUI.
@Suite struct PlaybackEfficiencyTests {
    // MARK: Publishing the time

    @Test func aNewSecondIsAlwaysPublished() {
        #expect(PlaybackClock.shouldPublish(5.01, after: 4.99, isVisible: true))
        #expect(PlaybackClock.shouldPublish(5.01, after: 4.99, isVisible: false))
        // Also backwards, after a seek.
        #expect(PlaybackClock.shouldPublish(1.9, after: 2.1, isVisible: false))
    }

    @Test func withinASecondOnlyAQuarterSecondStepIsPublished() {
        #expect(!PlaybackClock.shouldPublish(5.03, after: 5.0, isVisible: true))
        #expect(!PlaybackClock.shouldPublish(5.24, after: 5.0, isVisible: true))
        #expect(PlaybackClock.shouldPublish(5.25, after: 5.0, isVisible: true))
    }

    @Test func aHiddenWindowGetsTheTimeOnceASecond() {
        #expect(!PlaybackClock.shouldPublish(5.9, after: 5.0, isVisible: false))
        #expect(PlaybackClock.shouldPublish(6.0, after: 5.0, isVisible: false))
    }

    /// Thirty ticks a second for ten seconds publish about four times a
    /// second when visible and once a second when hidden.
    @Test func publishingRate() {
        func count(isVisible: Bool) -> Int {
            var published = 0.0, count = 0
            for tick in 1...300 {
                let time = Double(tick) / 30
                if PlaybackClock.shouldPublish(time, after: published, isVisible: isVisible) {
                    published = time
                    count += 1
                }
            }
            return count
        }
        #expect((30...50).contains(count(isVisible: true)))
        #expect(count(isVisible: false) == 10)
    }

    // MARK: Drawing the spectrum

    private static let size = CGSize(width: 96, height: 34)

    /// Draws into a bitmap whose first row is the top, and returns the alpha
    /// of every pixel, row by row.
    private func alpha(levels: [Float], style: VisualizerStyle) -> [[UInt8]] {
        let width = Int(Self.size.width), height = Int(Self.size.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            // The painter's origin is the top left.
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            SpectrumPainter(
                levels: levels, style: style,
                lit: CGColor(red: 1, green: 1, blue: 1, alpha: 1), unlit: CGColor(red: 1, green: 1, blue: 1, alpha: 0.1)
            ).draw(in: context, size: Self.size)
        }
        return (0..<height).map { row in (0..<width).map { pixels[(row * width + $0) * 4 + 3] } }
    }

    @Test func noLevelsDrawNothing() {
        for style in VisualizerStyle.allCases {
            #expect(alpha(levels: [], style: style).allSatisfy { $0.allSatisfy { $0 == 0 } }, "\(style.name)")
        }
    }

    @Test func aFullBarIsLitToTheTopAndAnEmptyOneIsNot() {
        // Two bands: the left one full, the right one empty.
        let rows = alpha(levels: [1, 0], style: .bars)
        // The top segment of the seven that fit starts four points down.
        let top = rows[5]
        #expect(top[10] > 200)
        #expect(top[80] < 60)
        #expect(top[80] > 0, "an empty bar still shows its unlit segments")
    }

    @Test func aCurveIsHighWhereTheLevelIsHigh() {
        for style in [VisualizerStyle.wave, .line] {
            let rows = alpha(levels: [1, 1, 0, 0], style: style)
            // Near the top there is ink on the left only.
            #expect(rows[1][5] > 100, "\(style.name)")
            #expect(rows[1][90] == 0, "\(style.name)")
            // The baseline is drawn all the way across.
            #expect(rows[32][90] > 0, "\(style.name)")
        }
    }

    @Test func everyStyleDrawsEveryInput() {
        let inputs: [[Float]] = [[0.7], [Float](repeating: 0, count: 24), [Float](repeating: 1, count: 24), [3, -1, 0.5]]
        for style in VisualizerStyle.allCases {
            for levels in inputs {
                #expect(alpha(levels: levels, style: style).contains { $0.contains { $0 > 0 } }, "\(style.name)")
            }
        }
    }
}
