import AppKit

/// Handing the user over to another app. The launcher gets out of the way first.
@MainActor
enum ExternalApp {
    static func reveal(_ url: URL) {
        NotificationCenter.default.post(name: .olloLeaveForOtherApp, object: nil)

        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }
}
