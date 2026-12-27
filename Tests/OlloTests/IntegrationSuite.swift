import AppKit
import Testing

/// Parent suite for tests that call real CoreGraphics / ScreenCaptureKit.
///
/// - Serialized: CoreGraphics aborts (`CGS_REQUIRE_INIT`) if display and capture
///   APIs are first used from several threads at once, which parallel tests do.
/// - `prepare()` connects to the window server once before the first test.
///
/// Add new integration suites as `extension Integration { @Suite struct ... }`.
@Suite("Integration (needs Screen Recording)", .serialized)
enum Integration {
    @MainActor
    private static let connection: NSApplication = NSApplication.shared

    @MainActor
    static func prepare() {
        _ = connection
    }
}
