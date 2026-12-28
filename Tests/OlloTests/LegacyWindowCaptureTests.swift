import Testing

@testable import Ollo

@Suite struct LegacyWindowCaptureTests {
    @Test func theOlderCaptureCallIsStillThere() {
        // If a macOS update removes it, this says why full-screen windows stopped working.
        #expect(LegacyWindowCapture.isAvailable)
    }

    @Test func aWindowThatDoesNotExistGivesNothing() {
        #expect(LegacyWindowCapture.image(of: 4_000_000_000) == nil)
    }
}
