// Sources/Ollo/Agent/AppDenylist.swift
import Foundation

/// Apps that AI programs may never see or capture: password managers and the like.
///
/// An entry containing a dot is a bundle identifier prefix (`com.1password` also covers
/// `com.1password.1password`). Any other entry is matched against the app's name,
/// ignoring case, as a substring.
struct AppDenylist: Equatable, Sendable {
    static let none = AppDenylist(entries: [])

    let entries: [String]

    init(entries: [String]) {
        var seen = Set<String>()

        self.entries = entries
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The built-in list plus the apps the user added in Settings.
    static func current() -> AppDenylist {
        AppDenylist(
            entries: AppConfig.shared.agent.blockedApps + SettingsStore.shared.extraBlockedApps
        )
    }

    func isBlocked(appName: String, bundleID: String?) -> Bool {
        let name = appName.lowercased()
        let bundle = bundleID?.lowercased() ?? ""

        return entries.contains { entry in
            entry.contains(".")
                ? !bundle.isEmpty && bundle.hasPrefix(entry)
                : name.contains(entry)
        }
    }

    func isBlocked(_ window: WindowInfo) -> Bool {
        isBlocked(appName: window.app, bundleID: window.bundleId)
    }
}
