// Sources/Ollo/Models/DisplayGeometry.swift
import CoreGraphics

enum DisplayGeometry {
    /// Index of the display frame that overlaps `frame` the most.
    /// Used to decide which display "contains" the Ollo panel, which can be
    /// dragged across displays. Returns nil if `frame` overlaps none of them.
    /// Ties go to the earlier display.
    static func indexOfDisplay(
        mostOverlapping frame: CGRect,
        in displayFrames: [CGRect]
    ) -> Int? {
        var best: (index: Int, area: CGFloat)?

        for (index, displayFrame) in displayFrames.enumerated() {
            let overlap = displayFrame.intersection(frame)
            guard !overlap.isNull else { continue }

            let area = overlap.width * overlap.height
            guard area > 0 else { continue }

            if best == nil || area > best!.area {
                best = (index, area)
            }
        }

        return best?.index
    }
}
