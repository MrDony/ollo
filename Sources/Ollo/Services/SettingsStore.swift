// Sources/Ollo/Services/SettingsStore.swift
import Foundation

/// User-changeable settings, persisted in UserDefaults.
/// `app.json` holds the defaults and strings; this holds what the user picked.
///
/// `@unchecked Sendable`: UserDefaults is documented as thread-safe, but the
/// SDK does not mark it `Sendable`.
struct SettingsStore: @unchecked Sendable {
    static let shared = SettingsStore(
        defaults: .standard, protectedBlocked: KeychainList(name: "extraBlockedApps"))

    private let defaults: UserDefaults
    /// A second copy of the blocked apps that other programs cannot edit.
    private let protectedBlocked: (any ProtectedList)?

    init(defaults: UserDefaults, protectedBlocked: (any ProtectedList)? = nil) {
        self.defaults = defaults
        self.protectedBlocked = protectedBlocked
    }

    private enum Key {
        static let captureQuality = "captureQuality"
        static let extraBlockedApps = "extraBlockedApps"
        static let copyModeEnabled = "copyModeEnabled"
        static let delayEnabled = "delayEnabled"
        static let lastRegion = "lastRegion"
        static let imageFormat = "imageFormat"
        static let showsCursor = "showsCursor"
        static let screenshotFolder = "screenshotFolder"
        static let showsMenuBarIcon = "showsMenuBarIcon"
        static let shortcutPrefix = "shortcut."
    }

    var captureQuality: CaptureQuality {
        get {
            defaults.string(forKey: Key.captureQuality)
                .flatMap(CaptureQuality.init(rawValue:)) ?? .high
        }
        nonmutating set {
            defaults.set(newValue.rawValue, forKey: Key.captureQuality)
        }
    }

    /// Apps the user added to the blocked list, on top of the built-in ones.
    ///
    /// An app in either copy is blocked, so taking one out of preferences does not unblock
    /// it. The protected copy is remade from preferences after an update of Ollo.
    var extraBlockedApps: [String] {
        get {
            let plain = defaults.stringArray(forKey: Key.extraBlockedApps) ?? []
            guard let protectedBlocked else { return plain }

            let kept = protectedBlocked.load()
            let all = kept + plain.filter { !kept.contains($0) }
            if all != kept { protectedBlocked.save(all) }
            return all
        }
        nonmutating set {
            defaults.set(newValue, forKey: Key.extraBlockedApps)
            protectedBlocked?.save(newValue)
        }
    }

    /// Copy Mode: also put new captures on the clipboard. Remembered between launches so
    /// the global shortcut, which works without the launcher, can honour it.
    var copyModeEnabled: Bool {
        get { defaults.bool(forKey: Key.copyModeEnabled) }
        nonmutating set { defaults.set(newValue, forKey: Key.copyModeEnabled) }
    }

    /// Count down before capturing.
    var delayEnabled: Bool {
        get { defaults.bool(forKey: Key.delayEnabled) }
        nonmutating set { defaults.set(newValue, forKey: Key.delayEnabled) }
    }

    /// The area last selected by hand, for "repeat last area".
    var lastRegion: LastRegion? {
        get {
            defaults.data(forKey: Key.lastRegion)
                .flatMap { try? JSONDecoder().decode(LastRegion.self, from: $0) }
        }
        nonmutating set {
            defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.lastRegion)
        }
    }

    var imageFormat: ImageFormat {
        get { defaults.string(forKey: Key.imageFormat).flatMap(ImageFormat.init(rawValue:)) ?? .png }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Key.imageFormat) }
    }

    /// Whether the mouse pointer appears in captures.
    var showsCursor: Bool {
        get { defaults.bool(forKey: Key.showsCursor) }
        nonmutating set { defaults.set(newValue, forKey: Key.showsCursor) }
    }

    /// Folder chosen for new screenshots; nil means Ollo's own folder.
    var screenshotFolder: String? {
        get { defaults.string(forKey: Key.screenshotFolder) }
        nonmutating set {
            if let newValue { defaults.set(newValue, forKey: Key.screenshotFolder) }
            else { defaults.removeObject(forKey: Key.screenshotFolder) }
        }
    }

    var showsMenuBarIcon: Bool {
        get { defaults.object(forKey: Key.showsMenuBarIcon) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.showsMenuBarIcon) }
    }

    func shortcut(for action: ShortcutAction) -> Shortcut {
        defaults.data(forKey: Key.shortcutPrefix + action.rawValue)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
            ?? action.defaultShortcut
    }

    func setShortcut(_ shortcut: Shortcut, for action: ShortcutAction) {
        let key = Key.shortcutPrefix + action.rawValue

        if shortcut == action.defaultShortcut {
            defaults.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(shortcut) {
            defaults.set(data, forKey: key)
        }
    }

    /// Why `shortcut` cannot be used for `action`, or nil if it can.
    func problem(with shortcut: Shortcut, for action: ShortcutAction) -> ShortcutProblem? {
        if !shortcut.isSafeGlobally { return .needsModifier }

        let taken = ShortcutAction.allCases.contains { other in
            let existing = self.shortcut(for: other)
            return other != action && existing.keyCode == shortcut.keyCode
                && existing.modifiers == shortcut.modifiers
        }

        return taken ? .alreadyUsed : nil
    }
}
