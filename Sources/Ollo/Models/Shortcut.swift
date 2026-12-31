import Foundation

/// The shortcuts that work from any app.
enum ShortcutAction: String, CaseIterable {
    case openOllo
    case captureScreen
    case repeatArea

    var defaultShortcut: Shortcut {
        switch self {
        case .openOllo: Shortcut(keyCode: 49, modifiers: .option, key: "Space")
        case .captureScreen: Shortcut(keyCode: 18, modifiers: [.command, .shift], key: "1")
        case .repeatArea: Shortcut(keyCode: 19, modifiers: [.command, .shift], key: "2")
        }
    }
}

enum ShortcutProblem {
    case needsModifier
    case alreadyUsed
}

struct Shortcut: Codable, Equatable {
    struct Modifiers: OptionSet, Codable, Equatable {
        let rawValue: Int
        static let control = Modifiers(rawValue: 1)
        static let option = Modifiers(rawValue: 2)
        static let shift = Modifiers(rawValue: 4)
        static let command = Modifiers(rawValue: 8)
    }

    var keyCode: UInt32
    var modifiers: Modifiers
    /// The key's name as shown to the user, such as "Space" or "K".
    var key: String

    /// In the order macOS writes them.
    var display: String {
        let symbols: [(Modifiers, String)] = [
            (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
        ]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + key
    }

    /// Names for keys that have no printable character.
    static let namedKeys: [UInt32: String] = [
        36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 117: "Forward Delete",
        115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
        100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19",
    ]

    var isFunctionKey: Bool {
        key.count > 1 && key.hasPrefix("F") && Int(key.dropFirst()) != nil
    }

    /// A global shortcut takes the keys away from every app, so plain typing and the
    /// common ⌘ commands (⌘C, ⌘V, ⌘Q…) are not allowed.
    var isSafeGlobally: Bool {
        if isFunctionKey { return true }
        if modifiers.contains(.control) || modifiers.contains(.option) { return true }
        return modifiers.contains(.command) && (modifiers.contains(.shift) || key == "Space")
    }
}
