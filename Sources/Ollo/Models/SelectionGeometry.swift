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

    // MARK: - Adjusting an existing selection

    /// The sides of a selection being dragged. A corner is two sides.
    struct Edges: OptionSet, Equatable {
        let rawValue: Int
        static let left = Edges(rawValue: 1)
        static let right = Edges(rawValue: 2)
        static let bottom = Edges(rawValue: 4)
        static let top = Edges(rawValue: 8)
    }

    enum Grab: Equatable {
        case move
        case resize(Edges)
    }

    /// What a press at `point` takes hold of; nil means start a new selection.
    /// Coordinates are bottom-left origin, so `top` is `maxY`.
    static func grab(at point: CGPoint, in rect: CGRect, tolerance: CGFloat = 8) -> Grab? {
        guard rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point) else { return nil }

        var edges: Edges = []
        let toLeft = abs(point.x - rect.minX), toRight = abs(point.x - rect.maxX)
        let toBottom = abs(point.y - rect.minY), toTop = abs(point.y - rect.maxY)
        if min(toLeft, toRight) <= tolerance { edges.insert(toLeft < toRight ? .left : .right) }
        if min(toBottom, toTop) <= tolerance { edges.insert(toBottom < toTop ? .bottom : .top) }

        return edges.isEmpty ? .move : .resize(edges)
    }

    /// Drags the given sides of `rect` to `point`. Dragging past the opposite side flips it.
    static func resized(_ rect: CGRect, edges: Edges, to point: CGPoint, within bounds: CGRect) -> CGRect {
        var start = CGPoint(x: rect.minX, y: rect.minY)
        var end = CGPoint(x: rect.maxX, y: rect.maxY)
        if edges.contains(.left) { start.x = point.x }
        if edges.contains(.right) { end.x = point.x }
        if edges.contains(.bottom) { start.y = point.y }
        if edges.contains(.top) { end.y = point.y }
        return self.rect(from: start, to: end, within: bounds)
    }

    /// Moves `rect`, keeping its size and stopping at the edges of `bounds`.
    static func moved(_ rect: CGRect, dx: CGFloat, dy: CGFloat, within bounds: CGRect) -> CGRect {
        var result = rect.offsetBy(dx: dx.rounded(), dy: dy.rounded())
        result.origin.x = min(max(result.origin.x, bounds.minX), bounds.maxX - rect.width)
        result.origin.y = min(max(result.origin.y, bounds.minY), bounds.maxY - rect.height)
        return result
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
