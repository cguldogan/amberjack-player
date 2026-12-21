import SwiftUI

/// The dark "screen": time, scrolling title, file info and spectrum.
struct DisplayView: View {
    @Environment(\.skin) private var skin
    @Environment(PlayerModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                TimeButton()
                VStack(alignment: .leading, spacing: 3) {
                    Marquee(text: title)
                        .frame(height: 17)
                    Text(subtitle)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(skin.textDim)
                        .lineLimit(1)
                }
            }
            VisualizerButton()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(skin.panel))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(skin.stroke))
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

/// The clock. Clicking it switches between elapsed and remaining time.
private struct TimeButton: View {
    @Environment(\.skin) private var skin
    @Environment(PlayerModel.self) private var model

    var body: some View {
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
            .foregroundStyle(skin.accent)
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
}

/// The spectrum. Clicking it steps through the styles.
private struct VisualizerButton: View {
    @Environment(PlayerModel.self) private var model

    var body: some View {
        Button {
            model.visualizerStyle = model.visualizerStyle.next
        } label: {
            LiveSpectrum(model: model, style: model.visualizerStyle)
                .frame(height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("Click to change the visualizer")
        .accessibilityLabel("Visualizer")
        .accessibilityValue(model.visualizerStyle.name)
    }
}

/// One line of text that scrolls sideways when it does not fit.
struct Marquee: View {
    @Environment(\.skin) private var skin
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
            .foregroundStyle(skin.text)
            .lineLimit(1)
            .fixedSize()
    }
}
