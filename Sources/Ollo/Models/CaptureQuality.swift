// Sources/Ollo/Models/CaptureQuality.swift
import CoreGraphics

/// Output resolution of captures. Chosen in Settings.
enum CaptureQuality: String, CaseIterable, Identifiable {
    case low
    case medium
    case high

    var id: Self { self }

    /// Longest edge, in pixels, of a Medium capture.
    static let mediumMaxLongEdge = 2560.0

    /// Pixel size of a capture covering `points` on a display with `scale` pixels per point.
    /// - high: native pixels.
    /// - medium: native pixels, scaled down so the longest edge is at most `mediumMaxLongEdge`.
    /// - low: one pixel per point.
    func outputSize(points: CGSize, scale: Double) -> (width: Int, height: Int) {
        let effectiveScale: Double

        switch self {
        case .high:
            effectiveScale = scale

        case .low:
            effectiveScale = 1

        case .medium:
            let longestNative = max(points.width, points.height) * scale

            effectiveScale =
                longestNative > Self.mediumMaxLongEdge
                ? scale * Self.mediumMaxLongEdge / longestNative
                : scale
        }

        return (
            width: max(1, Int((points.width * effectiveScale).rounded())),
            height: max(1, Int((points.height * effectiveScale).rounded()))
        )
    }
}
