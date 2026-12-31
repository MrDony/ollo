import Foundation

/// The optional pause before a capture, to open a menu or hover over something first.
/// Ollo gets out of the way and counts down. AI captures are never delayed.
@MainActor
enum CaptureDelay {
    static let seconds = 3
    private(set) static var isCounting = false

    /// `tick` is told the seconds left, once a second.
    static func countdown(
        from seconds: Int,
        tick: (Int) -> Void,
        sleep: () async -> Void = { try? await Task.sleep(nanoseconds: 1_000_000_000) }
    ) async {
        for left in stride(from: seconds, to: 0, by: -1) {
            tick(left)
            await sleep()
        }
    }

    /// Returns at once when the delay is off. False if a countdown is already running, in
    /// which case nothing should be captured.
    static func wait() async -> Bool {
        guard SettingsStore.shared.delayEnabled else { return true }
        guard !isCounting else { return false }
        isCounting = true
        defer { isCounting = false }

        NotificationCenter.default.post(name: .olloDismissRequested, object: nil)
        await countdown(from: seconds) { left in
            GeneralUtils.generateToast(
                title: "Capturing in \(left)…", message: "Get the screen ready", type: "info")
        }
        NotificationCenter.default.post(name: .olloHideToast, object: nil)
        return true
    }
}
