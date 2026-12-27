import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit
import Testing

@testable import Ollo

/// Integration tests that call real ScreenCaptureKit.
/// They need Screen Recording permission for whichever process runs `swift test`.
/// Captures are written to the real screenshots directory by `ScreenshotService`,
/// so each test deletes the file it created.
extension Integration {
    @Suite("Capture resolution")
    struct CaptureResolutionTests {
        @MainActor
        init() { Integration.prepare() }

        private func pixelSize(of url: URL) throws -> (width: Int, height: Int) {
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            let properties = try #require(
                CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            )
            let width = try #require(properties[kCGImagePropertyPixelWidth] as? Int)
            let height = try #require(properties[kCGImagePropertyPixelHeight] as? Int)
            return (width, height)
        }

        private func nativePixelSize(of displayID: CGDirectDisplayID) throws -> (width: Int, height: Int) {
            let mode = try #require(CGDisplayCopyDisplayMode(displayID))
            return (mode.pixelWidth, mode.pixelHeight)
        }

        @Test("This Screen capture is saved at the display's native pixel size")
        func mainDisplayIsNativePixels() async throws {
            let url = try await ScreenshotService.captureMainDisplay()
            defer { try? FileManager.default.removeItem(at: url) }

            let actual = try pixelSize(of: url)
            let expected = try nativePixelSize(of: CGMainDisplayID())

            #expect(actual.width == expected.width)
            #expect(actual.height == expected.height)
        }

        @MainActor
        @Test("Window capture is saved at the window's native pixel size")
        func windowIsNativePixels() async throws {
            let windows = try await ScreenshotService.availableWindows()
            // Use an on-screen window: off-screen ones can fail to start a stream.
            let onScreen = windows.first { $0.isOnCurrentDesktop }
            let option = try #require(
                onScreen,
                "No capturable window is open on the current desktop"
            )

            let scale = Double(SCContentFilter(desktopIndependentWindow: option.window).pointPixelScale)
            let url = try await ScreenshotService.captureWindow(option)
            defer { try? FileManager.default.removeItem(at: url) }

            let actual = try pixelSize(of: url)

            // Allow 1px for rounding of fractional window frames.
            #expect(abs(actual.width - Int(option.window.frame.width * scale)) <= 1)
            #expect(abs(actual.height - Int(option.window.frame.height * scale)) <= 1)
            #expect(scale > 1 || actual.width == Int(option.window.frame.width))
        }

        @MainActor
        @Test("Every display capture is saved at that display's native pixel size")
        func everyDisplayIsNativePixels() async throws {
            let displays = try await ScreenshotService.availableDisplays()
            try #require(!displays.isEmpty)

            for option in displays {
                let url = try await ScreenshotService.captureDisplay(option)
                defer { try? FileManager.default.removeItem(at: url) }

                let actual = try pixelSize(of: url)
                let expected = try nativePixelSize(of: option.id)

                #expect(actual.width == expected.width, "display \(option.id) width")
                #expect(actual.height == expected.height, "display \(option.id) height")
            }
        }
    }
}
