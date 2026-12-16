import SwiftUI

/// A colour skin for the player window. Skins change colours only; the layout
/// is the same in all of them.
struct Skin: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    /// Whether system controls (list selection, menus) should render dark.
    let isDark: Bool

    private let backgroundHex: UInt32
    private let panelHex: UInt32
    private let keyHex: UInt32
    private let keyPressedHex: UInt32
    private let accentHex: UInt32
    private let textHex: UInt32
    private let textDimHex: UInt32

    init(
        id: String, name: String, isDark: Bool = true,
        background: UInt32, panel: UInt32, key: UInt32, keyPressed: UInt32,
        accent: UInt32, text: UInt32, textDim: UInt32
    ) {
        self.id = id
        self.name = name
        self.isDark = isDark
        backgroundHex = background
        panelHex = panel
        keyHex = key
        keyPressedHex = keyPressed
        accentHex = accent
        textHex = text
        textDimHex = textDim
    }

    var background: Color { Color(hex: backgroundHex) }
    var panel: Color { Color(hex: panelHex) }
    var key: Color { Color(hex: keyHex) }
    var keyPressed: Color { Color(hex: keyPressedHex) }
    var accent: Color { Color(hex: accentHex) }
    var accentDim: Color { accent.opacity(0.22) }
    var text: Color { Color(hex: textHex) }
    var textDim: Color { Color(hex: textDimHex) }
    /// Hairlines and key outlines.
    var stroke: Color { isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.14) }
}

extension Skin {
    static let amber = Skin(
        id: "amber", name: "Amber",
        background: 0x1D1E22, panel: 0x0C0D0E, key: 0x2B2D33, keyPressed: 0x3A3D45,
        accent: 0xFFB13B, text: 0xE8E6E1, textDim: 0x8B8D94
    )
    static let phosphor = Skin(
        id: "phosphor", name: "Phosphor",
        background: 0x161A17, panel: 0x070A08, key: 0x232A25, keyPressed: 0x303A33,
        accent: 0x5BF08A, text: 0xDDE8DF, textDim: 0x7F8F84
    )
    static let glacier = Skin(
        id: "glacier", name: "Glacier",
        background: 0x18202B, panel: 0x0A0F16, key: 0x25303F, keyPressed: 0x334255,
        accent: 0x5CC8FF, text: 0xE2EAF3, textDim: 0x8493A6
    )
    static let orchid = Skin(
        id: "orchid", name: "Orchid",
        background: 0x211B29, panel: 0x0F0B14, key: 0x30283B, keyPressed: 0x40364E,
        accent: 0xF078D2, text: 0xECE4F2, textDim: 0x9389A0
    )
    static let graphite = Skin(
        id: "graphite", name: "Graphite",
        background: 0x222222, panel: 0x0E0E0E, key: 0x303030, keyPressed: 0x424242,
        accent: 0xF2F2F2, text: 0xDADADA, textDim: 0x8A8A8A
    )
    static let paper = Skin(
        id: "paper", name: "Paper", isDark: false,
        background: 0xECE9E2, panel: 0xFBFAF7, key: 0xDDD9D0, keyPressed: 0xCBC6BB,
        accent: 0xC2410C, text: 0x26241F, textDim: 0x6F6B62
    )

    /// The first skin is the default.
    static let all: [Skin] = [.amber, .phosphor, .glacier, .orchid, .graphite, .paper]

    /// The skin with the given id, or the default for a missing or unknown id.
    static func named(_ id: String?) -> Skin {
        all.first { $0.id == id } ?? .amber
    }
}

extension EnvironmentValues {
    @Entry var skin: Skin = .amber
}
