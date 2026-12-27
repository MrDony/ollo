import CoreGraphics
import Testing

@testable import Ollo

@Suite("BlankImageDetector")
struct BlankImageDetectorTests {
    private func makeImage(
        width: Int = 200, height: Int = 120,
        draw: (CGContext) -> Void
    ) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        draw(context)
        return try #require(context.makeImage())
    }

    @Test("A fully transparent image is transparent")
    func transparent() throws {
        let image = try makeImage { _ in }
        #expect(BlankImageDetector.classify(image) == .transparent)
    }

    @Test("A flat opaque image is uniform, not transparent")
    func uniform() throws {
        let image = try makeImage {
            $0.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            $0.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
        }
        #expect(BlankImageDetector.classify(image) == .uniform)
    }

    @Test("An image with content is normal")
    func normal() throws {
        let image = try makeImage {
            $0.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            $0.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
            $0.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            $0.fill(CGRect(x: 40, y: 30, width: 100, height: 60))
        }
        #expect(BlankImageDetector.classify(image) == .normal)
    }

    @Test("A small element on a large transparent canvas is still content")
    func smallElement() throws {
        let image = try makeImage(width: 1600, height: 1000) {
            $0.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            $0.fill(CGRect(x: 600, y: 400, width: 400, height: 200))
        }
        #expect(BlankImageDetector.classify(image) == .normal)
    }

    @Test("A very large image is handled")
    func large() throws {
        let image = try makeImage(width: 5120, height: 2880) { _ in }
        #expect(BlankImageDetector.classify(image) == .transparent)
    }
}
