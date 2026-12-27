import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import Ollo

extension Integration {
    @Suite("Region capture")
    struct RegionCaptureTests {
        @MainActor
        init() { Integration.prepare() }

        private func load(_ url: URL) throws -> CGImage {
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        }

        private func rgba(_ image: CGImage) -> [UInt8] {
            let w = image.width, h = image.height
            var buffer = [UInt8](repeating: 0, count: w * h * 4)
            buffer.withUnsafeMutableBytes { pointer in
                let context = CGContext(
                    data: pointer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                    bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
                context?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            return buffer
        }

        private func meanDifference(_ a: CGImage, _ b: CGImage) -> Double {
            guard a.width == b.width, a.height == b.height else { return .infinity }
            let x = rgba(a), y = rgba(b)
            var sum = 0, count = 0
            var i = 0
            while i < x.count {
                sum += abs(Int(x[i]) - Int(y[i])) + abs(Int(x[i + 1]) - Int(y[i + 1]))
                    + abs(Int(x[i + 2]) - Int(y[i + 2]))
                count += 3
                i += 4 * 7
            }
            return Double(sum) / Double(max(count / 7, 1))
        }

        @MainActor
        @Test("Region capture has the selected size at native density and comes from the right place")
        func capturesTheSelectedArea() async throws {
            let screens = NSScreen.screens
            let screen = try #require(
                screens.first {
                    ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                        as? CGDirectDisplayID) == CGMainDisplayID()
                }
            )

            // 480 x 240 points anchored to the TOP-LEFT of the display, expressed in
            // AppKit coordinates (bottom-left origin).
            let selection = RegionSelection(
                displayID: CGMainDisplayID(),
                displayFrame: screen.frame,
                selectionRect: CGRect(
                    x: screen.frame.minX,
                    y: screen.frame.maxY - 240,
                    width: 480,
                    height: 240
                )
            )

            // The screen can change between captures (a clock, terminal output), so the
            // region is compared with full captures taken just before and just after it.
            let beforeURL = try await ScreenshotService.captureMainDisplay()
            defer { try? FileManager.default.removeItem(at: beforeURL) }
            let regionURL = try await ScreenshotService.captureRegion(selection)
            defer { try? FileManager.default.removeItem(at: regionURL) }
            let afterURL = try await ScreenshotService.captureMainDisplay()
            defer { try? FileManager.default.removeItem(at: afterURL) }

            let region = try load(regionURL)
            let fulls = [try load(beforeURL), try load(afterURL)]
            let scale = Double(screen.backingScaleFactor)

            #expect(region.width == Int(480 * scale))
            #expect(region.height == Int(240 * scale))

            // The region must match the top-left of a full capture, and not the
            // bottom-left (which would mean the y axis was flipped).
            func crops(top: Bool) throws -> [CGImage] {
                try fulls.map { full in
                    let y = top ? 0 : full.height - region.height
                    return try #require(
                        full.cropping(
                            to: CGRect(x: 0, y: y, width: region.width, height: region.height)
                        )
                    )
                }
            }

            let diffTop = try crops(top: true).map { meanDifference(region, $0) }.min() ?? .infinity
            let diffBottom = try crops(top: false).map { meanDifference(region, $0) }.min() ?? .infinity

            #expect(diffTop <= diffBottom, "top \(diffTop) bottom \(diffBottom)")
            #expect(diffTop < 10, "region differs from the matching crop: \(diffTop)")
        }

        @Test("A zero-size region is rejected")
        func rejectsEmptyRegion() async {
            let selection = RegionSelection(
                displayID: CGMainDisplayID(),
                displayFrame: CGRect(x: 0, y: 0, width: 1710, height: 1112),
                selectionRect: CGRect(x: 100, y: 100, width: 0, height: 0)
            )

            await #expect(throws: (any Error).self) {
                try await ScreenshotService.captureRegion(selection)
            }
        }
    }
}
