import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Ollo

@Suite("ThumbnailService")
struct ThumbnailServiceTests {
    /// Writes a solid PNG of the given pixel size to a unique temp file.
    private func makePNG(width: Int, height: Int) throws -> URL {
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ollo-test-\(UUID().uuidString).png")
        let destination = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
        return url
    }

    @Test("Thumbnail fits maxPixel and keeps the aspect ratio")
    func downscalesAndKeepsAspectRatio() async throws {
        let url = try makePNG(width: 1000, height: 500)
        defer { try? FileManager.default.removeItem(at: url) }

        let thumb = try #require(await ThumbnailService.thumbnail(for: url, maxPixel: 160))

        #expect(max(thumb.width, thumb.height) == 160)
        #expect(thumb.width == 160)
        #expect(thumb.height == 80)
    }

    @Test("Small thumbnails are written to the disk cache; large ones are not")
    func diskCachePolicy() async throws {
        let url = try makePNG(width: 800, height: 600)
        defer { try? FileManager.default.removeItem(at: url) }

        let smallCache = try #require(ThumbnailService.cacheFileURL(for: url, maxPixel: 192))
        let largeCache = try #require(ThumbnailService.cacheFileURL(for: url, maxPixel: 1600))
        defer {
            try? FileManager.default.removeItem(at: smallCache)
            try? FileManager.default.removeItem(at: largeCache)
        }

        _ = await ThumbnailService.thumbnail(for: url, maxPixel: 192)
        _ = await ThumbnailService.thumbnail(for: url, maxPixel: 1600)

        #expect(FileManager.default.fileExists(atPath: smallCache.path))
        #expect(!FileManager.default.fileExists(atPath: largeCache.path))
    }

    @Test("A replaced file gets a new thumbnail, not the stale one")
    func replacedFileIsNotServedStale() async throws {
        let url = try makePNG(width: 400, height: 400)
        defer { try? FileManager.default.removeItem(at: url) }
        let staleCache = try #require(ThumbnailService.cacheFileURL(for: url, maxPixel: 128))
        defer { try? FileManager.default.removeItem(at: staleCache) }

        let first = try #require(await ThumbnailService.thumbnail(for: url, maxPixel: 128))
        #expect(first.width == 128 && first.height == 128)

        // Replace the file with a different shape (different size and mtime).
        let replacement = try makePNG(width: 600, height: 300)
        defer { try? FileManager.default.removeItem(at: replacement) }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: replacement)

        let second = try #require(await ThumbnailService.thumbnail(for: url, maxPixel: 128))
        #expect(second.width == 128 && second.height == 64)

        if let newCache = ThumbnailService.cacheFileURL(for: url, maxPixel: 128) {
            try? FileManager.default.removeItem(at: newCache)
        }
    }

    @Test("A missing file returns nil instead of crashing")
    func missingFile() async {
        let url = URL(fileURLWithPath: "/nonexistent/ollo-\(UUID().uuidString).png")
        let thumb = await ThumbnailService.thumbnail(for: url, maxPixel: 128)
        #expect(thumb == nil)
    }
}
