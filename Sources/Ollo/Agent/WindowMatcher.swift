// Sources/Ollo/Agent/WindowMatcher.swift
import Foundation

struct WindowQuery: Equatable, Sendable {
    var windowId: UInt32?
    var app: String?
    var title: String?
}

enum WindowMatch: Equatable, Sendable {
    case found(WindowInfo)
    case notFound
    case ambiguous([WindowInfo])
}

enum WindowMatcher {
    /// Finds the window an AI client asked for.
    ///
    /// - `windowId` matches exactly and ignores the other fields.
    /// - `app` matches the application name or bundle identifier, ignoring case,
    ///   by substring.
    /// - `title` matches by substring, ignoring case. If several windows match
    ///   but exactly one title is an exact match, that one wins.
    /// - Several remaining matches are reported as ambiguous, sorted by ID, so the
    ///   client can pick one from `list-windows`.
    static func match(_ query: WindowQuery, in windows: [WindowInfo]) -> WindowMatch {
        if let id = query.windowId {
            return windows.first { $0.id == id }.map(WindowMatch.found) ?? .notFound
        }

        let app = normalized(query.app)
        let title = normalized(query.title)

        let matches = windows.filter { window in
            if let app {
                let name = window.app.lowercased()
                let bundle = window.bundleId?.lowercased() ?? ""

                guard name.contains(app) || bundle == app || bundle.contains(app) else {
                    return false
                }
            }

            if let title, !window.title.lowercased().contains(title) {
                return false
            }

            return true
        }
        .sorted { $0.id < $1.id }

        switch matches.count {
        case 0:
            return .notFound

        case 1:
            return .found(matches[0])

        default:
            if let title {
                let exact = matches.filter { $0.title.lowercased() == title }

                if exact.count == 1 {
                    return .found(exact[0])
                }
            }

            return .ambiguous(matches)
        }
    }

    private static func normalized(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
