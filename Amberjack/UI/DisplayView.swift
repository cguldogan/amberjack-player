import SwiftUI

/// The dark "screen": time, scrolling title, file info and spectrum.
struct DisplayView: View {
    @Environment(PlayerModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                timeButton
                VStack(alignment: .leading, spacing: 3) {
                    Marquee(text: title)
                        .frame(height: 17)
                    Text(subtitle)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(1)
                }
            }
            SpectrumView(levels: model.levels)
                .frame(height: 34)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.stroke))
    }

    private var timeButton: some View {
        Button {
            model.showRemaining.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: stateSymbol)
                    .font(.system(size: 11))
                    .frame(width: 12)
                Text(timeText)
                    .font(.system(size: 30, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .fixedSize()
            }
            .foregroundStyle(Theme.accent)
            .frame(minWidth: 128, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("Click to switch between elapsed and remaining time")
        .accessibilityLabel(model.showRemaining ? "Remaining time" : "Elapsed time")
        .accessibilityValue(timeText)
    }

    private var stateSymbol: String {
        switch model.state {
        case .playing: "play.fill"
        case .paused: "pause.fill"
        case .stopped: "stop.fill"
        }
    }

    private var timeText: String {
        if model.showRemaining, model.duration > 0 {
            return "-" + TimeFormat.clock(max(model.duration - model.elapsed, 0))
        }
        return TimeFormat.clock(model.elapsed)
    }

    private var title: String {
        guard let track = model.playlist.current else { return "Amberjack" }
        if let index = model.playlist.currentIndex {
            return "\(index + 1). \(track.displayTitle)"
        }
        return track.displayTitle
    }

    private var subtitle: String {
        guard let track = model.playlist.current else { return "Drop audio files or folders to start" }
        if model.unplayable.contains(track.id) { return "This file cannot be played" }
        if model.formatInfo.isEmpty { return "Ready" }
        return model.formatInfo + " · " + TimeFormat.clock(model.duration)
    }
}

/// One line of text that scrolls sideways when it does not fit.
struct Marquee: View {
    let text: String
    @State private var textWidth: CGFloat = 0
    private let gap: CGFloat = 40
    private let speed: Double = 28

    var body: some View {
        GeometryReader { geometry in
            Group {
                if textWidth > geometry.size.width {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                        let period = Double(textWidth + gap)
                        let shift = (context.date.timeIntervalSinceReferenceDate * speed)
                            .truncatingRemainder(dividingBy: period)
                        HStack(spacing: gap) {
                            label
                            label
                        }
                        .offset(x: -shift)
                    }
                } else {
                    label
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .leading)
            .clipped()
        }
        .background(
            label.hidden().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
        )
        .accessibilityElement()
        .accessibilityLabel(text)
    }

    private var label: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .fixedSize()
    }
}

/// Segmented level bars.
struct SpectrumView: View {
    let levels: [Float]

    var body: some View {
        Canvas { context, size in
            let count = levels.count
            guard count > 0 else { return }
            let spacing: CGFloat = 3
            let barWidth = (size.width - spacing * CGFloat(count - 1)) / CGFloat(count)
            let segmentHeight: CGFloat = 3
            let segmentGap: CGFloat = 1.5
            let rows = Int((size.height + segmentGap) / (segmentHeight + segmentGap))
            for (index, level) in levels.enumerated() {
                let lit = Int((CGFloat(level) * CGFloat(rows)).rounded())
                let x = CGFloat(index) * (barWidth + spacing)
                for row in 0..<rows {
                    let y = size.height - CGFloat(row + 1) * (segmentHeight + segmentGap) + segmentGap
                    let rect = CGRect(x: x, y: y, width: barWidth, height: segmentHeight)
                    context.fill(Path(rect), with: .color(row < lit ? Theme.accent : Theme.accentDim.opacity(0.35)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
