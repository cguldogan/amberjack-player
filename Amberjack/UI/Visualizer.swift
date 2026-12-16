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

/// The band levels, drawn in the chosen style.
struct SpectrumView: View {
    @Environment(\.skin) private var skin
    let levels: [Float]
    var style: VisualizerStyle = .bars

    var body: some View {
        // Read here: the drawing closure cannot see the environment.
        let lit = skin.accent
        let unlit = skin.accentDim.opacity(0.35)
        Canvas { context, size in
            guard !levels.isEmpty else { return }
            switch style {
            case .bars: drawBars(&context, size, lit: lit, unlit: unlit)
            case .mirror: drawMirror(&context, size, lit: lit, unlit: unlit)
            case .dots: drawDots(&context, size, lit: lit, unlit: unlit)
            case .wave: drawCurve(&context, size, lit: lit, unlit: unlit, filled: true)
            case .line: drawCurve(&context, size, lit: lit, unlit: unlit, filled: false)
            }
        }
    }

    // MARK: Segmented styles

    private func rows(_ size: CGSize) -> Int {
        SpectrumLayout.rowCount(height: size.height)
    }

    private func segment(band: Int, row: Int, size: CGSize) -> CGRect {
        SpectrumLayout.segment(band: band, row: row, bands: levels.count, size: size)
    }

    /// Segmented bars growing from the bottom.
    private func drawBars(_ context: inout GraphicsContext, _ size: CGSize, lit: Color, unlit: Color) {
        let rows = rows(size)
        for (band, level) in levels.enumerated() {
            let count = SpectrumLayout.litRows(level: level, rows: rows)
            for row in 0..<rows {
                context.fill(Path(segment(band: band, row: row, size: size)), with: .color(row < count ? lit : unlit))
            }
        }
    }

    /// Segmented bars growing both ways from the middle.
    private func drawMirror(_ context: inout GraphicsContext, _ size: CGSize, lit: Color, unlit: Color) {
        let rows = rows(size)
        for (band, level) in levels.enumerated() {
            for row in 0..<rows {
                let isLit = SpectrumLayout.isMirrorLit(row: row, level: level, rows: rows)
                context.fill(Path(segment(band: band, row: row, size: size)), with: .color(isLit ? lit : unlit))
            }
        }
    }

    /// Only the top segment of each bar is fully lit, over a faint trail.
    private func drawDots(_ context: inout GraphicsContext, _ size: CGSize, lit: Color, unlit: Color) {
        let rows = rows(size)
        let trail = lit.opacity(0.3)
        for (band, level) in levels.enumerated() {
            let count = SpectrumLayout.litRows(level: level, rows: rows)
            for row in 0..<rows {
                let colour = row == count - 1 ? lit : (row < count ? trail : unlit)
                context.fill(Path(segment(band: band, row: row, size: size)), with: .color(colour))
            }
        }
    }

    // MARK: Curve styles

    /// A smooth curve through the band levels, as a filled area or a line.
    private func drawCurve(
        _ context: inout GraphicsContext, _ size: CGSize, lit: Color, unlit: Color, filled: Bool
    ) {
        let inset: CGFloat = 1
        let floor = size.height - inset
        var baseline = Path()
        baseline.move(to: CGPoint(x: 0, y: floor))
        baseline.addLine(to: CGPoint(x: size.width, y: floor))
        context.stroke(baseline, with: .color(unlit), lineWidth: 1)
        // Silence leaves only the baseline, as dark as the unlit bars.
        guard levels.contains(where: { $0 > 0 }) else { return }

        let points = SpectrumLayout.curvePoints(levels: levels, size: size, inset: inset)
        var curve = Path()
        curve.move(to: points[0])
        // Horizontal control points keep the curve from overshooting the levels.
        for (from, to) in zip(points, points.dropFirst()) {
            let middle = (from.x + to.x) / 2
            curve.addCurve(to: to, control1: CGPoint(x: middle, y: from.y), control2: CGPoint(x: middle, y: to.y))
        }

        if filled {
            var area = curve
            area.addLine(to: CGPoint(x: size.width, y: floor))
            area.addLine(to: CGPoint(x: 0, y: floor))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(
                Gradient(colors: [lit.opacity(0.75), lit.opacity(0.12)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)
            ))
        }
        context.stroke(curve, with: .color(lit), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
    }
}
