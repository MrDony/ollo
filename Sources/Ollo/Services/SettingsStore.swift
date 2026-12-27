// Sources/Ollo/Services/SettingsStore.swift
import Foundation

/// User-changeable settings, persisted in UserDefaults.
/// `app.json` holds the defaults and strings; this holds what the user picked.
///
/// `@unchecked Sendable`: UserDefaults is documented as thread-safe, but the
/// SDK does not mark it `Sendable`.
struct SettingsStore: @unchecked Sendable {
    static let shared = SettingsStore(defaults: .standard)

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private enum Key {
        static let captureQuality = "captureQuality"
        static let extraBlockedApps = "extraBlockedApps"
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
    var extraBlockedApps: [String] {
        get { defaults.stringArray(forKey: Key.extraBlockedApps) ?? [] }
        nonmutating set { defaults.set(newValue, forKey: Key.extraBlockedApps) }
    }
}
