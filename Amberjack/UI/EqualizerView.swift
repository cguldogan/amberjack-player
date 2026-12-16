import SwiftUI

struct EqualizerView: View {
    @Environment(\.skin) private var skin
    @Environment(PlayerModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                Button(model.eqEnabled ? "ON" : "OFF") { model.eqEnabled.toggle() }
                    .keyStyle(isOn: model.eqEnabled)
                    .accessibilityLabel("Equalizer")
                    .accessibilityValue(model.eqEnabled ? "On" : "Off")
                Button("RESET") { model.resetEqualizer() }
                    .keyStyle()
                Spacer()
                Text("±12 dB")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(skin.textDim)
            }
            HStack(alignment: .top, spacing: 0) {
                band("PRE", value: $model.preamp, label: "Preamp")
                Rectangle().fill(skin.stroke)
                    .frame(width: 1, height: 84)
                    .padding(.horizontal, 4)
                ForEach(AudioEngine.eqFrequencies.indices, id: \.self) { index in
                    let frequency = AudioEngine.eqFrequencies[index]
                    band(Self.shortName(frequency), value: $model.eqGains[index], label: "\(Int(frequency)) hertz")
                }
            }
            .opacity(model.eqEnabled ? 1 : 0.45)
        }
        .padding(12)
        .background(skin.background)
        .overlay(alignment: .top) { Rectangle().fill(skin.stroke).frame(height: 1) }
    }

    private func band(_ name: String, value: Binding<Float>, label: String) -> some View {
        VStack(spacing: 5) {
            GainSlider(value: value, range: AudioEngine.gainRange, label: label)
                .frame(height: 84)
            Text(name)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(skin.textDim)
        }
        .frame(maxWidth: .infinity)
    }

    private static func shortName(_ frequency: Float) -> String {
        frequency >= 1000 ? "\(Int(frequency / 1000))k" : "\(Int(frequency))"
    }
}
