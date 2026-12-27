// Sources/Ollo/Models/SelectionGeometry.swift
import CoreGraphics

enum SelectionGeometry {
    /// A drag shorter than this (in points, either axis) counts as a click.
    static let minimumDragSize: CGFloat = 4

    /// Rectangle spanned by a drag from `start` to `end`, in any direction,
    /// clamped to `bounds` and snapped to whole points.
    static func rect(
        from start: CGPoint,
        to end: CGPoint,
        within bounds: CGRect
    ) -> CGRect {
        let a = clamp(start, to: bounds)
        let b = clamp(end, to: bounds)

        let minX = clampX(min(a.x, b.x).rounded(), to: bounds)
        let maxX = clampX(max(a.x, b.x).rounded(), to: bounds)
        let minY = clampY(min(a.y, b.y).rounded(), to: bounds)
        let maxY = clampY(max(a.y, b.y).rounded(), to: bounds)

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    static func isLargeEnough(_ rect: CGRect) -> Bool {
        rect.width >= minimumDragSize && rect.height >= minimumDragSize
    }

    private static func clamp(_ point: CGPoint, to bounds: CGRect) -> CGPoint {
        CGPoint(x: clampX(point.x, to: bounds), y: clampY(point.y, to: bounds))
    }

    private static func clampX(_ value: CGFloat, to bounds: CGRect) -> CGFloat {
        min(max(value, bounds.minX), bounds.maxX)
    }

    private static func clampY(_ value: CGFloat, to bounds: CGRect) -> CGFloat {
        min(max(value, bounds.minY), bounds.maxY)
    }
}
