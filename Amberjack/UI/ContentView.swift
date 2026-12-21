import SwiftUI

struct ContentView: View {
    @Environment(\.skin) private var skin
    @Environment(PlayerModel.self) private var model

    // Nothing here reads the playing time or the spectrum levels. Those
    // change many times a second, and the views that show them (the clock,
    // the spectrum and the seek bar) read them themselves, so that only they
    // are worked out again and not the whole window.
    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                DisplayView()
                SeekBar()
                ControlsView()
            }
            .padding(.horizontal, 12)
            .padding(.top, 2)
            .padding(.bottom, 12)
            if model.showEqualizer {
                EqualizerView()
            }
            if model.showPlaylist {
                PlaylistView()
            }
        }
        .frame(width: Theme.width)
        .background(windowBackground.ignoresSafeArea())
        .tint(skin.accent)
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls, playFirst: model.playlist.isEmpty)
            return true
        }
    }

    /// Fills the window, including the hidden title bar, which is where the
    /// window drags from. The name sits beside the traffic lights.
    private var windowBackground: some View {
        skin.background.overlay(alignment: .top) {
            Text("AMBERJACK")
                .font(.system(size: 10, weight: .bold))
                .tracking(3)
                .foregroundStyle(skin.textDim)
                .frame(height: 28)
                .accessibilityHidden(true)
        }
    }

}

/// The position in the track, which can be dragged.
struct SeekBar: View {
    @Environment(PlayerModel.self) private var model
    /// Slider position while the user drags the seek bar.
    @State private var scrubPosition: Double?

    var body: some View {
        let fraction = model.duration > 0 ? model.elapsed / model.duration : 0
        BarSlider(
            value: scrubPosition ?? fraction,
            label: "Position",
            onChange: { scrubPosition = $0 },
            onCommit: { position in
                model.seek(to: position * model.duration)
                scrubPosition = nil
            }
        )
        .disabled(model.state == .stopped)
        .opacity(model.state == .stopped ? 0.5 : 1)
    }
}

struct ControlsView: View {
    @Environment(\.skin) private var skin
    @Environment(PlayerModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 4) {
            key("backward.end.fill", "Previous") { model.previous() }
            key(model.state == .playing ? "pause.fill" : "play.fill", model.state == .playing ? "Pause" : "Play") {
                model.togglePlayPause()
            }
            key("stop.fill", "Stop") { model.stop() }
            key("forward.end.fill", "Next") { model.next() }
            key("eject.fill", "Add files or folders") { model.openFiles() }

            Spacer(minLength: 4)

            Image(systemName: model.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 10))
                .foregroundStyle(skin.textDim)
                .frame(width: 16)
            BarSlider(value: Double(model.volume), label: "Volume", onChange: { model.volume = Float($0) })
                .frame(minWidth: 48, maxWidth: 90)

            Spacer(minLength: 4)

            key("shuffle", "Shuffle", isOn: model.playlist.shuffle) { model.toggleShuffle() }
            key(model.playlist.repeatMode == .one ? "repeat.1" : "repeat",
                "Repeat: \(model.playlist.repeatMode.label)",
                isOn: model.playlist.repeatMode != .off) { model.cycleRepeat() }
            Button("EQ") { model.showEqualizer.toggle() }
                .keyStyle(isOn: model.showEqualizer)
                .help("Equalizer")
            Button("PL") { model.showPlaylist.toggle() }
                .keyStyle(isOn: model.showPlaylist)
                .help("Playlist")
                .accessibilityLabel("Playlist")
        }
    }

    private func key(_ symbol: String, _ label: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .keyStyle(isOn: isOn)
        .help(label)
        .accessibilityLabel(label)
    }
}
