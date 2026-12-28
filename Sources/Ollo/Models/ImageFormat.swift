import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// File format for new captures. Chosen in Settings.
enum ImageFormat: String, CaseIterable, Identifiable, Sendable {
    case png
    case jpeg

    var id: Self { self }

    var fileExtension: String { self == .png ? "png" : "jpg" }
    var type: UTType { self == .png ? .png : .jpeg }

    /// Extensions the library shows, whatever format is chosen now.
    static let libraryExtensions: Set<String> = ["png", "jpg", "jpeg"]

    static let jpegQuality = 0.9

    /// Writes `image` to `url`. JPEG has no transparency, so it is flattened onto white
    /// (a window's rounded corners would otherwise come out black).
    func write(_ image: CGImage, to url: URL) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, type.identifier as CFString, 1, nil)
        else { return false }

        var options: [CFString: Any] = [:]
        var output = image
        if self == .jpeg {
            options[kCGImageDestinationLossyCompressionQuality] = Self.jpegQuality
            output = Self.flattened(image) ?? image
        }
        CGImageDestinationAddImage(destination, output, options as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }

    static func flattened(_ image: CGImage) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        return context.makeImage()
    }
}
