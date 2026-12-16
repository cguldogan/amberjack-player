import SwiftUI

/// A thin horizontal slider over 0...1. `onChange` fires while dragging,
/// `onCommit` once when the drag ends.
struct BarSlider: View {
    @Environment(\.skin) private var skin
    let value: Double
    let label: String
    var onChange: (Double) -> Void = { _ in }
    var onCommit: (Double) -> Void = { _ in }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let fraction = min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(skin.panel)
                    .frame(height: 5)
                Capsule().fill(skin.accent)
                    .frame(width: max(5, width * fraction), height: 5)
                Circle().fill(skin.text)
                    .frame(width: 11, height: 11)
                    .offset(x: (width - 11) * fraction)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { onChange(position($0.location.x, in: width)) }
                    .onEnded { onCommit(position($0.location.x, in: width)) }
            )
        }
        .frame(height: 16)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { value }, set: { onChange($0); onCommit($0) }), in: 0...1) {
                Text(label)
            }
        }
    }

    private func position(_ x: CGFloat, in width: CGFloat) -> Double {
        guard width > 11 else { return 0 }
        return min(max((x - 5.5) / (width - 11), 0), 1)
    }
}

/// A vertical gain slider, snapping to the centre near zero.
struct GainSlider: View {
    @Environment(\.skin) private var skin
    @Binding var value: Float
    let range: ClosedRange<Float>
    let label: String

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let span = range.upperBound - range.lowerBound
            let fraction = CGFloat((value - range.lowerBound) / span)
            ZStack(alignment: .top) {
                Capsule().fill(skin.panel)
                    .frame(width: 4)
                Rectangle().fill(skin.stroke)
                    .frame(width: 12, height: 1)
                    .offset(y: height / 2)
                RoundedRectangle(cornerRadius: 2).fill(value == 0 ? skin.text : skin.accent)
                    .frame(width: 16, height: 8)
                    .offset(y: (height - 8) * (1 - fraction))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    guard height > 8 else { return }
                    let position = 1 - min(max((drag.location.y - 4) / (height - 8), 0), 1)
                    let gain = range.lowerBound + Float(position) * span
                    value = abs(gain) < 0.6 ? 0 : (gain * 2).rounded() / 2
                }
            )
        }
        .accessibilityRepresentation {
            Slider(value: $value, in: range, step: 0.5) { Text(label) }
        }
    }
}
