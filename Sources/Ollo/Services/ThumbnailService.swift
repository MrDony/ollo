// Sources/Ollo/Services/ThumbnailService.swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Produces downscaled images for the library, preview and toasts.
///
/// PNG cannot be decoded at reduced size, so a thumbnail costs about as much CPU as
/// a full decode the first time. The savings come from decoding once, off the main
/// thread, and caching: in memory (bounded by pixel cost) and, for small thumbnails,
/// on disk under Caches so later launches skip the PNG decode entirely.
enum ThumbnailService {
    private final class Entry {
        let image: CGImage

        init(_ image: CGImage) {
            self.image = image
        }
    }

    // NSCache is thread-safe; the compiler cannot see that.
    nonisolated(unsafe) private static let memory: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>()
        cache.totalCostLimit = 200 * 1024 * 1024
        cache.countLimit = 600
        return cache
    }()

    /// Largest `maxPixel` that is also written to the disk cache.
    static let diskCacheMaxPixel = 512

    static func thumbnail(for url: URL, maxPixel: Int) async -> CGImage? {
        await Task.detached(priority: .utility) {
            load(url: url, maxPixel: maxPixel)
        }.value
    }

    /// The picture's size in pixels, read from its header.
    static func pixelSize(of url: URL) -> CGSize {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return .zero }

        return CGSize(width: width, height: height)
    }

    static func cacheFileURL(for url: URL, maxPixel: Int) -> URL? {
        guard
            let caches = FileManager.default.urls(
                for: .cachesDirectory,
                in: .userDomainMask
            ).first
        else {
            return nil
        }

        return
            caches
            .appendingPathComponent(AppConfig.shared.app.name, isDirectory: true)
            .appendingPathComponent("Thumbnails", isDirectory: true)
            .appendingPathComponent(
                "\(url.lastPathComponent)-\(maxPixel)-\(stamp(for: url)).png"
            )
    }

    // MARK: - Private

    /// Changes when the file is replaced, so stale thumbnails are never reused.
    private static func stamp(for url: URL) -> String {
        // A URL remembers what it was told about its file; ask afresh.
        var url = url
        url.removeAllCachedResourceValues()
        let values = try? url.resourceValues(forKeys: [
            .contentModificationDateKey, .fileSizeKey,
        ])
        let modified = Int(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)

        return "\(modified)-\(values?.fileSize ?? 0)"
    }

    private static func load(url: URL, maxPixel: Int) -> CGImage? {
        let key = "\(url.path)|\(maxPixel)|\(stamp(for: url))" as NSString

        if let hit = memory.object(forKey: key) {
            return hit.image
        }

        let diskURL =
            maxPixel <= diskCacheMaxPixel
            ? cacheFileURL(for: url, maxPixel: maxPixel)
            : nil

        if let diskURL, let cached = readImage(at: diskURL) {
            store(cached, forKey: key)
            return cached
        }

        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]

        guard
            let image = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                options as CFDictionary
            )
        else {
            return nil
        }

        store(image, forKey: key)

        if let diskURL {
            write(image, to: diskURL)
        }

        return image
    }

    private static func store(_ image: CGImage, forKey key: NSString) {
        memory.setObject(
            Entry(image),
            forKey: key,
            cost: image.width * image.height * 4
        )
    }

    private static func readImage(at url: URL) -> CGImage? {
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil)
        else {
            return nil
        }

        return CGImageSourceCreateImageAtIndex(
            source,
            0,
            [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        )
    }

    private static func write(_ image: CGImage, to url: URL) {
        let directory = url.deletingLastPathComponent()

        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        } catch {
            print("Ollo (ThumbnailService.swift): could not create cache directory: \(error)")
            return
        }

        guard
            let destination = CGImageDestinationCreateWithURL(
                url as CFURL,
                UTType.png.identifier as CFString,
                1,
                nil
            )
        else {
            return
        }

        CGImageDestinationAddImage(destination, image, nil)

        if !CGImageDestinationFinalize(destination) {
            print("Ollo (ThumbnailService.swift): could not write thumbnail \(url.lastPathComponent)")
        }
    }
}
