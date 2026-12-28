import SwiftUI

/// "Night": near-black and one violet, with white type.
enum Theme {
    static let ink = Color(hex: 0x0D0715)
    static let deep = Color(hex: 0x08040D)
    static let accent = Color(hex: 0xA24BF0)
    /// The violet of words: one in each headline, and small highlights.
    static let highlight = Color(hex: 0xC266FF)
    static let focus = Color(hex: 0xCFA3FF)
    static let outline = Color(hex: 0xBA78FF).opacity(0.55)

    static let text = Color.white
    static let secondary = Color(hex: 0xC4BCD1)
    static let muted = Color(hex: 0x948BA3)

    static let success = Color(hex: 0x6FD6A0)
    static let warning = Color(hex: 0xFFB35C)
    static let danger = Color(hex: 0xFF8B98)

    /// Glass over the light: thin enough to see the grid and the glow through it.
    static let panel = deep.opacity(0.34)
    static let line = Color(hex: 0xB26CFF).opacity(0.2)
    static let raised = text.opacity(0.06)
    /// What the cursor is on. A soft fill and nothing else.
    static let selection = text.opacity(0.09)

    static let smallRadius: CGFloat = 10
    static let radius: CGFloat = 14
    static let panelRadius: CGFloat = 24

    /// Selection and page changes.
    static let motion = Animation.spring(response: 0.32, dampingFraction: 0.84)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}
