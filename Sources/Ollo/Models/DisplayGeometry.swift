// Sources/Ollo/Models/DisplayGeometry.swift
import CoreGraphics

enum DisplayGeometry {
    /// The origin that puts a window of `size` in the exact middle of `display`.
    /// (`NSWindow.center()` puts it above the middle.)
    static func centeredOrigin(for size: CGSize, in display: CGRect) -> CGPoint {
        CGPoint(
            x: (display.midX - size.width / 2).rounded(),
            y: (display.midY - size.height / 2).rounded())
    }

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

    /// True for a window in full screen: as wide as a display and as tall, give or
    /// take the menu bar and camera notch it sits under.
    static func fillsDisplay(_ size: CGSize, displays: [CGSize]) -> Bool {
        displays.contains { size.width == $0.width && size.height >= $0.height - 40 }
    }
}
