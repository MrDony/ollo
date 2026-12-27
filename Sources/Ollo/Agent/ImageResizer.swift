// Sources/Ollo/Agent/ImageResizer.swift
import CoreGraphics

enum ImageResizer {
    /// Returns `image` unchanged if its longest side is already within `maxDimension`,
    /// otherwise a copy scaled down to fit, keeping the aspect ratio.
    static func downscale(_ image: CGImage, maxDimension: Int) -> CGImage {
        let longest = max(image.width, image.height)

        guard maxDimension > 0, longest > maxDimension else { return image }

        let ratio = Double(maxDimension) / Double(longest)
        let width = max(1, Int((Double(image.width) * ratio).rounded()))
        let height = max(1, Int((Double(image.height) * ratio).rounded()))

        guard
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else {
            return image
        }

        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        return context.makeImage() ?? image
    }
}
