import SwiftUI

enum Theme {
    static let width: CGFloat = 420

    static let background = Color(hex: 0x1D1E22)
    static let panel = Color(hex: 0x0C0D0E)
    static let key = Color(hex: 0x2B2D33)
    static let keyPressed = Color(hex: 0x3A3D45)
    static let stroke = Color.white.opacity(0.08)
    static let accent = Color(hex: 0xFFB13B)
    static let accentDim = Color(hex: 0xFFB13B).opacity(0.22)
    static let text = Color(hex: 0xE8E6E1)
    static let textDim = Color(hex: 0x8B8D94)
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
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isOn ? Theme.accent : Theme.text)
            .padding(.horizontal, 2)
            .frame(minWidth: 28, minHeight: 26)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(configuration.isPressed ? Theme.keyPressed : Theme.key)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isOn ? Theme.accent.opacity(0.5) : Theme.stroke)
            )
            .contentShape(Rectangle())
    }
}

extension View {
    /// Styles a button as a key. Keys stay out of the keyboard focus loop so
    /// that Space always means play/pause; every action is also in the menus.
    func keyStyle(isOn: Bool = false) -> some View {
        buttonStyle(KeyButtonStyle(isOn: isOn)).focusable(false)
    }
}
