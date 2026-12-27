// Sources/Ollo/Agent/BlankImageDetector.swift
import CoreGraphics

enum ImageContent: Equatable, Sendable {
    /// Every pixel is fully transparent: nothing was rendered.
    case transparent
    /// Opaque, but a single flat colour. Can be real (an empty document).
    case uniform
    case normal
}

enum BlankImageDetector {
    /// ScreenCaptureKit reports success for helper windows that render nothing and
    /// returns a fully transparent image. Only `.transparent` is treated as a failure.
    static func classify(_ image: CGImage) -> ImageContent {
        // Sample a small copy; cheap even for 5K captures.
        let side = 48
        var pixels = [UInt8](repeating: 0, count: side * side * 4)

        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress,
                    width: side,
                    height: side,
                    bitsPerComponent: 8,
                    bytesPerRow: side * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else {
                return false
            }

            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }

        // If sampling fails, do not reject the capture.
        guard drawn else { return .normal }

        var minimum = [Int](repeating: 255, count: 4)
        var maximum = [Int](repeating: 0, count: 4)

        for index in stride(from: 0, to: pixels.count, by: 4) {
            for channel in 0..<4 {
                let value = Int(pixels[index + channel])
                minimum[channel] = min(minimum[channel], value)
                maximum[channel] = max(maximum[channel], value)
            }
        }

        if maximum[3] == 0 {
            return .transparent
        }

        let isFlat = (0..<4).allSatisfy { maximum[$0] - minimum[$0] <= 2 }
        return isFlat ? .uniform : .normal
    }
}
