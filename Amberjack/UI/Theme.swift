import SwiftUI

enum Theme {
    static let width: CGFloat = 420
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// A small dark key, lit in the accent colour when `isOn`.
struct KeyButtonStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        Key(configuration: configuration, isOn: isOn)
    }

    /// A view of its own, so that it can read the skin from the environment.
    private struct Key: View {
        @Environment(\.skin) private var skin
        let configuration: Configuration
        let isOn: Bool

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isOn ? skin.accent : skin.text)
                .padding(.horizontal, 2)
                .frame(minWidth: 28, minHeight: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(configuration.isPressed ? skin.keyPressed : skin.key)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(isOn ? skin.accent.opacity(0.5) : skin.stroke)
                )
                .contentShape(Rectangle())
        }
    }
}

extension View {
    /// Styles a button as a key. Keys stay out of the keyboard focus loop so
    /// that Space always means play/pause; every action is also in the menus.
    func keyStyle(isOn: Bool = false) -> some View {
        buttonStyle(KeyButtonStyle(isOn: isOn)).focusable(false)
    }
}
