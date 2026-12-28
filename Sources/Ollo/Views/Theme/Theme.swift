import SwiftUI

/// "Dusk": the colours, sizes and type shared by every screen.
enum Theme {
    static let ink = Color(hex: 0x130C20)
    static let deep = Color(hex: 0x0E0818)
    static let accent = Color(hex: 0x8B4AE3)
    static let focus = Color(hex: 0xC2A4F4)
    static let pink = Color(hex: 0xF25FB0)
    static let blue = Color(hex: 0x4F7BFF)
    static let amber = Color(hex: 0xFF9E6B)

    static let text = Color(hex: 0xF0E8FF)
    static let secondary = Color(hex: 0xBDB2D2)
    static let muted = Color(hex: 0x968CAC)

    static let success = Color(hex: 0x6FD6A0)
    static let warning = Color(hex: 0xFFB35C)
    static let danger = Color(hex: 0xFF8B98)

    /// Glass over the wave: dark enough to read on, thin enough to see it move.
    static let panel = ink.opacity(0.58)
    static let line = text.opacity(0.11)
    static let raised = text.opacity(0.06)
    static let selection = accent.opacity(0.28)

    static let smallRadius: CGFloat = 8
    static let radius: CGFloat = 14
    static let panelRadius: CGFloat = 22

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
