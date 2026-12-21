import AppKit
import SwiftUI

/// How the spectrum in the display is drawn. Clicking the spectrum steps
/// through the styles in this order.
enum VisualizerStyle: String, CaseIterable, Identifiable, Sendable {
    case bars, mirror, dots, wave, line

    var id: String { rawValue }

    var name: String {
        switch self {
        case .bars: "Bars"
        case .mirror: "Mirror"
        case .dots: "Dots"
        case .wave: "Wave"
        case .line: "Line"
        }
    }

    /// The style after this one, wrapping round to the first.
    var next: VisualizerStyle {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }

    /// The style with the given raw value, or the default for a missing or unknown one.
    static func named(_ rawValue: String?) -> VisualizerStyle {
        rawValue.flatMap(VisualizerStyle.init(rawValue:)) ?? .bars
    }
}

/// The arithmetic behind the drawing, kept apart from the view so it can be tested.
enum SpectrumLayout {
    static let spacing: CGFloat = 3
    static let segmentHeight: CGFloat = 3
    static let segmentGap: CGFloat = 1.5

    /// How many whole segments fit in the given height.
    static func rowCount(height: CGFloat) -> Int {
        max(Int((height + segmentGap) / (segmentHeight + segmentGap)), 0)
    }

    /// How many segments, counted from the bottom, a level in 0...1 lights.
    static func litRows(level: Float, rows: Int) -> Int {
        let clamped = min(max(level, 0), 1)
        return Int((CGFloat(clamped) * CGFloat(rows)).rounded())
    }

    /// Whether a row is lit when the bar grows both ways from the middle.
    static func isMirrorLit(row: Int, level: Float, rows: Int) -> Bool {
        guard level > 0 else { return false }
        let middle = Double(rows - 1) / 2
        let reach = Double(min(level, 1)) * Double(rows) / 2
        return abs(Double(row) - middle) < max(reach, 0.5)
    }

    /// The rectangle of one segment; row 0 is at the bottom.
    static func segment(band: Int, row: Int, bands: Int, size: CGSize) -> CGRect {
        let width = (size.width - spacing * CGFloat(bands - 1)) / CGFloat(bands)
        let y = size.height - CGFloat(row + 1) * (segmentHeight + segmentGap) + segmentGap
        return CGRect(x: CGFloat(band) * (width + spacing), y: y, width: width, height: segmentHeight)
    }

    /// One point per band for the curve styles, spread over the full width.
    static func curvePoints(levels: [Float], size: CGSize, inset: CGFloat = 1) -> [CGPoint] {
        let step = levels.count > 1 ? size.width / CGFloat(levels.count - 1) : 0
        let floor = size.height - inset
        return levels.enumerated().map { index, level in
            let clamped = CGFloat(min(max(level, 0), 1))
            return CGPoint(x: CGFloat(index) * step, y: floor - clamped * (size.height - inset * 2))
        }
    }
}

/// Draws the band levels in a style with Core Graphics. The origin is at the
/// top left, as in the views that use it.
struct SpectrumPainter {
    var levels: [Float]
    var style: VisualizerStyle
    var lit: CGColor
    var unlit: CGColor

    func draw(in context: CGContext, size: CGSize) {
        guard !levels.isEmpty, size.width > 0, size.height > 0 else { return }
        switch style {
        case .bars:
            drawSegments(context, size) { row, count, _, _ in row < count ? .lit : .unlit }
        case .mirror:
            drawSegments(context, size) { row, _, level, rows in
                SpectrumLayout.isMirrorLit(row: row, level: level, rows: rows) ? .lit : .unlit
            }
        case .dots:
            // Only the top segment of each bar is fully lit, over a faint trail.
            drawSegments(context, size) { row, count, _, _ in
                row == count - 1 ? .lit : (row < count ? .trail : .unlit)
            }
        case .wave: drawCurve(context, size, filled: true)
        case .line: drawCurve(context, size, filled: false)
        }
    }

    // MARK: Segmented styles

    private enum Shade { case lit, trail, unlit }

    /// Fills every segment in the shade `shade` gives it, from the row, the
    /// number of rows the level lights, the level and the row count. All the
    /// segments of one shade are filled in one go.
    private func drawSegments(
        _ context: CGContext, _ size: CGSize,
        shade: (_ row: Int, _ count: Int, _ level: Float, _ rows: Int) -> Shade
    ) {
        let rows = SpectrumLayout.rowCount(height: size.height)
        var litRects: [CGRect] = [], trailRects: [CGRect] = [], unlitRects: [CGRect] = []
        for (band, level) in levels.enumerated() {
            let count = SpectrumLayout.litRows(level: level, rows: rows)
            for row in 0..<rows {
                let rect = SpectrumLayout.segment(band: band, row: row, bands: levels.count, size: size)
                switch shade(row, count, level, rows) {
                case .lit: litRects.append(rect)
                case .trail: trailRects.append(rect)
                case .unlit: unlitRects.append(rect)
                }
            }
        }
        context.setFillColor(unlit)
        context.fill(unlitRects)
        if !trailRects.isEmpty, let trail = lit.copy(alpha: lit.alpha * 0.3) {
            context.setFillColor(trail)
            context.fill(trailRects)
        }
        context.setFillColor(lit)
        context.fill(litRects)
    }

    // MARK: Curve styles

    /// A smooth curve through the band levels, as a filled area or a line.
    private func drawCurve(_ context: CGContext, _ size: CGSize, filled: Bool) {
        let inset: CGFloat = 1
        let floor = size.height - inset
        context.setLineWidth(1)
        context.setStrokeColor(unlit)
        context.move(to: CGPoint(x: 0, y: floor))
        context.addLine(to: CGPoint(x: size.width, y: floor))
        context.strokePath()
        // Silence leaves only the baseline, as dark as the unlit bars.
        guard levels.contains(where: { $0 > 0 }) else { return }

        let points = SpectrumLayout.curvePoints(levels: levels, size: size, inset: inset)
        let curve = CGMutablePath()
        curve.move(to: points[0])
        // Horizontal control points keep the curve from overshooting the levels.
        for (from, to) in zip(points, points.dropFirst()) {
            let middle = (from.x + to.x) / 2
            curve.addCurve(to: to, control1: CGPoint(x: middle, y: from.y), control2: CGPoint(x: middle, y: to.y))
        }

        if filled,
           let top = lit.copy(alpha: lit.alpha * 0.75), let bottom = lit.copy(alpha: lit.alpha * 0.12),
           let gradient = CGGradient(colorsSpace: nil, colors: [top, bottom] as CFArray, locations: [0, 1]),
           let area = curve.mutableCopy() {
            area.addLine(to: CGPoint(x: size.width, y: floor))
            area.addLine(to: CGPoint(x: 0, y: floor))
            area.closeSubpath()
            context.saveGState()
            context.addPath(area)
            context.clip()
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            context.restoreGState()
        }
        context.setStrokeColor(lit)
        context.setLineWidth(1.5)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addPath(curve)
        context.strokePath()
    }
}

/// The colours the spectrum is drawn in for a skin.
extension Skin {
    var spectrumLit: CGColor { NSColor(accent).cgColor }
    var spectrumUnlit: CGColor { NSColor(accentDim.opacity(0.35)).cgColor }
}

/// The band levels, drawn in the chosen style. A still picture: the player
/// window uses `LiveSpectrum`, which is redrawn without SwiftUI.
struct SpectrumView: View {
    @Environment(\.skin) private var skin
    let levels: [Float]
    var style: VisualizerStyle = .bars

    var body: some View {
        let painter = SpectrumPainter(levels: levels, style: style, lit: skin.spectrumLit, unlit: skin.spectrumUnlit)
        Canvas { context, size in
            context.withCGContext { painter.draw(in: $0, size: size) }
        }
    }
}

/// The moving spectrum in the player window. The levels change thirty times
/// a second. Passing them through SwiftUI makes it work out and draw the
/// window's views again each time, which cost a tenth of a processor core;
/// this view takes them straight from the model and redraws only itself.
struct LiveSpectrum: NSViewRepresentable {
    @Environment(\.skin) private var skin
    let model: PlayerModel
    var style: VisualizerStyle

    func makeNSView(context: Context) -> SpectrumNSView {
        let view = SpectrumNSView()
        view.levels = model.levels
        model.onLevels = { [weak view] in view?.levels = $0 }
        return view
    }

    func updateNSView(_ view: SpectrumNSView, context: Context) {
        view.style = style
        view.lit = skin.spectrumLit
        view.unlit = skin.spectrumUnlit
    }

    static func dismantleNSView(_ view: SpectrumNSView, coordinator: ()) {
        PlayerModel.shared.onLevels = nil
    }
}

final class SpectrumNSView: NSView {
    var levels: [Float] = [] { didSet { if levels != oldValue { needsDisplay = true } } }
    var style = VisualizerStyle.bars { didSet { if style != oldValue { needsDisplay = true } } }
    var lit = CGColor(gray: 1, alpha: 1) { didSet { needsDisplay = true } }
    var unlit = CGColor(gray: 1, alpha: 0.1) { didSet { needsDisplay = true } }

    // The top left is the origin, as `SpectrumLayout` expects.
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        SpectrumPainter(levels: levels, style: style, lit: lit, unlit: unlit).draw(in: context, size: bounds.size)
    }
}
