import AppKit
import CoreGraphics

struct RegionSelection {
    let displayID: CGDirectDisplayID
    /// The display's frame in AppKit global coordinates (bottom-left origin, points).
    let displayFrame: CGRect
    /// The selection in the same coordinate space as `displayFrame`.
    let selectionRect: CGRect

    /// The selection relative to the display, in points, with a top-left origin.
    /// This is what `SCStreamConfiguration.sourceRect` expects (verified in Phase 0).
    var displayRelativeRect: CGRect {
        CGRect(
            x: selectionRect.minX - displayFrame.minX,
            y: displayFrame.maxY - selectionRect.maxY,
            width: selectionRect.width,
            height: selectionRect.height
        )
    }
}

/// A selected area as it is remembered: relative to its display, from the top left.
struct LastRegion: Codable, Equatable {
    let displayID: UInt32
    let rect: CGRect
}
