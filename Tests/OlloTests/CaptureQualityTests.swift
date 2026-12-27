import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import Ollo

@Suite("CaptureQuality sizing")
struct CaptureQualityTests {
    private let macBookScreen = CGSize(width: 1710, height: 1112)

    @Test("High is native pixels")
    func high() {
        let size = CaptureQuality.high.outputSize(points: macBookScreen, scale: 2)
        #expect(size.width == 3420 && size.height == 2224)
    }

    @Test("Low is one pixel per point")
    func low() {
        let size = CaptureQuality.low.outputSize(points: macBookScreen, scale: 2)
        #expect(size.width == 1710 && size.height == 1112)
    }

    @Test("Medium caps the longest side and keeps the aspect ratio")
    func mediumCaps() {
        let size = CaptureQuality.medium.outputSize(points: macBookScreen, scale: 2)

        #expect(size.width == 2560)
        // 1112 * 2560 / 1710 = 1664.7...
        #expect(size.height == 1665)
    }

    @Test("Medium leaves small captures at native pixels")
    func mediumSmall() {
        let size = CaptureQuality.medium.outputSize(
            points: CGSize(width: 480, height: 240),
            scale: 2
        )
        #expect(size.width == 960 && size.height == 480)
    }

    @Test("Medium caps on the longest side for tall captures")
    func mediumTall() {
        let size = CaptureQuality.medium.outputSize(
            points: CGSize(width: 600, height: 2000),
            scale: 2
        )
        #expect(size.height == 2560)
        #expect(size.width == 768)
    }

    @Test("Non-Retina: High and Low match")
    func nonRetina() {
        let high = CaptureQuality.high.outputSize(points: CGSize(width: 1920, height: 1080), scale: 1)
        let low = CaptureQuality.low.outputSize(points: CGSize(width: 1920, height: 1080), scale: 1)
        #expect(high.width == low.width && high.height == low.height)
    }

    @Test("Never returns zero pixels")
    func neverZero() {
        for quality in CaptureQuality.allCases {
            let size = quality.outputSize(points: CGSize(width: 0.1, height: 0.1), scale: 1)
            #expect(size.width >= 1 && size.height >= 1)
        }
    }
}

@Suite("SettingsStore")
struct SettingsStoreTests {
    private func makeStore() -> (SettingsStore, String) {
        let suite = "ollo-tests-\(UUID().uuidString)"
        return (SettingsStore(defaults: UserDefaults(suiteName: suite)!), suite)
    }

    @Test("Defaults to High")
    func defaultIsHigh() {
        let (store, suite) = makeStore()
        defer { UserDefaults().removePersistentDomain(forName: suite) }

        #expect(store.captureQuality == .high)
    }

    @Test("Persists the chosen quality")
    func persists() {
        let (store, suite) = makeStore()
        defer { UserDefaults().removePersistentDomain(forName: suite) }

        for quality in CaptureQuality.allCases {
            store.captureQuality = quality
            #expect(store.captureQuality == quality)
        }
    }

    @Test("An unknown stored value falls back to High")
    func unknownValue() {
        let suite = "ollo-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }

        defaults.set("ultra", forKey: "captureQuality")

        #expect(SettingsStore(defaults: defaults).captureQuality == .high)
    }
}

extension Integration {
    @Suite("Capture quality (real captures)")
    struct CaptureQualityIntegrationTests {
        @MainActor
        init() { Integration.prepare() }

        private func pixelWidth(of url: URL) throws -> Int {
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            let properties = try #require(
                CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            )
            return try #require(properties[kCGImagePropertyPixelWidth] as? Int)
        }

        @Test("This Screen respects the selected quality")
        func mainDisplayFollowsQuality() async throws {
            let original = SettingsStore.shared.captureQuality
            defer { SettingsStore.shared.captureQuality = original }

            let mode = try #require(CGDisplayCopyDisplayMode(CGMainDisplayID()))
            let nativeWidth = mode.pixelWidth

            var widths: [CaptureQuality: Int] = [:]

            for quality in CaptureQuality.allCases {
                SettingsStore.shared.captureQuality = quality

                let url = try await ScreenshotService.captureMainDisplay()
                defer { try? FileManager.default.removeItem(at: url) }

                widths[quality] = try pixelWidth(of: url)
            }

            #expect(widths[.high] == nativeWidth)
            #expect(widths[.low] == mode.width)
            #expect(widths[.medium] == min(nativeWidth, Int(CaptureQuality.mediumMaxLongEdge)))
        }
    }
}
