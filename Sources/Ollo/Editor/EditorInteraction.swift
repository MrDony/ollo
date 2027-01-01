import AppKit
import SwiftUI

/// The ready-made sizes, as multiples of the normal line and type.
enum MarkSize: CaseIterable, Sendable {
    case small, medium, large, huge

    var scale: CGFloat {
        switch self {
        case .small: 0.6
        case .medium: 1
        case .large: 1.6
        case .huge: 2.6
        }
    }

    var label: String {
        switch self {
        case .small: "S"
        case .medium: "M"
        case .large: "L"
        case .huge: "XL"
        }
    }

    /// The preset `steps` away from `scale`, stopping at the ends.
    static func stepped(from scale: CGFloat, by steps: Int) -> MarkSize {
        let all = allCases
        let nearest = all.indices.min { abs(all[$0].scale - scale) < abs(all[$1].scale - scale) } ?? 1
        return all[min(max(nearest + steps, 0), all.count - 1)]
    }
}

extension EditorTool {
    /// The mark a drag with this tool draws, if it draws one.
    var shape: Annotation.Kind? {
        switch self {
        case .rectangle: .rectangle
        case .ellipse: .ellipse
        case .line: .line
        case .arrow: .arrow
        case .step: .step
        case .highlight: .highlight
        case .blur: .blur
        case .cover: .cover
        case .text, .crop: nil
        }
    }
}

/// What a press takes hold of.
enum EditorTarget: Equatable {
    case draw
    case move(UUID)
    case resize(UUID, Grip)
    case cropDraw
    case cropMove
    case cropResize(SelectionGeometry.Edges)

    /// Which part of a mark is being pulled. "bottom" means the smaller y, as in
    /// `SelectionGeometry`; in the picture's top-left space that is the upper side.
    enum Grip: Equatable {
        case box(SelectionGeometry.Edges)
        case tail, head
        case textSize
    }
}

extension Annotation {
    /// The rectangle the mark occupies. `unit` is `EditorRenderer.unit` of the picture.
    func bounds(unit: CGFloat) -> CGRect {
        switch kind {
        case .rectangle, .ellipse, .line, .arrow, .highlight, .blur, .cover:
            return EditorRenderer.normalized(start, end)
        case .step:
            let across = EditorRenderer.fontSize(unit: unit) * size * 1.7
            return CGRect(
                x: start.x - across / 2, y: start.y - across / 2, width: across, height: across)
        case .text(let string):
            let font = NSFont.systemFont(
                ofSize: EditorRenderer.fontSize(unit: unit) * size, weight: .bold)
            return CGRect(origin: start, size: (string as NSString).size(withAttributes: [.font: font]))
        }
    }

    /// Where the handles of a selected mark sit.
    func grips(unit: CGFloat) -> [(grip: EditorTarget.Grip, at: CGPoint)] {
        switch kind {
        case .line, .arrow:
            return [(.tail, start), (.head, end)]
        case .text:
            let box = bounds(unit: unit)
            return [(.textSize, CGPoint(x: box.maxX, y: box.maxY))]
        case .step:
            return []
        case .rectangle, .ellipse, .highlight, .blur, .cover:
            return EditorInteraction.handles(of: bounds(unit: unit)).map { (.box($0.edges), $0.at) }
        }
    }
}

/// Turns a press, a drag and a release into a change of the document.
enum EditorInteraction {
    /// The eight handles of a rectangle.
    static func handles(of rect: CGRect) -> [(edges: SelectionGeometry.Edges, at: CGPoint)] {
        [
            ([.left, .bottom], CGPoint(x: rect.minX, y: rect.minY)),
            ([.bottom], CGPoint(x: rect.midX, y: rect.minY)),
            ([.right, .bottom], CGPoint(x: rect.maxX, y: rect.minY)),
            ([.left], CGPoint(x: rect.minX, y: rect.midY)),
            ([.right], CGPoint(x: rect.maxX, y: rect.midY)),
            ([.left, .top], CGPoint(x: rect.minX, y: rect.maxY)),
            ([.top], CGPoint(x: rect.midX, y: rect.maxY)),
            ([.right, .top], CGPoint(x: rect.maxX, y: rect.maxY)),
        ]
    }

    /// What a press at `point` (picture pixels) would take hold of.
    static func target(
        at point: CGPoint, tool: EditorTool, document: EditorDocument, selected: UUID?,
        tolerance: CGFloat, unit: CGFloat
    ) -> EditorTarget {
        if tool == .crop {
            guard let crop = document.crop else { return .cropDraw }
            return switch SelectionGeometry.grab(at: point, in: crop, tolerance: tolerance) {
            case .move: .cropMove
            case .resize(let edges): .cropResize(edges)
            case nil: .cropDraw
            }
        }

        // The handles of the selected mark come before anything lying under them.
        if let chosen = document.annotations.first(where: { $0.id == selected }) {
            let near = chosen.grips(unit: unit)
                .map { (grip: $0.grip, distance: hypot($0.at.x - point.x, $0.at.y - point.y)) }
                .min { $0.distance < $1.distance }
            if let near, near.distance <= tolerance { return .resize(chosen.id, near.grip) }
        }

        if let mark = document.annotations.last(where: {
            $0.hit(point, tolerance: tolerance, unit: unit)
        }) {
            return .move(mark.id)
        }

        return .draw
    }

    /// Applies the drag from `start` to `end`. Returns the mark that should now be
    /// selected, if any.
    @discardableResult
    static func apply(
        _ target: EditorTarget, from start: CGPoint, to end: CGPoint,
        to document: inout EditorDocument,
        tool: EditorTool, color: EditorColor, size: CGFloat,
        bounds: CGRect, unit: CGFloat, minimumDrag: CGFloat
    ) -> UUID? {
        let dx = end.x - start.x, dy = end.y - start.y
        let dragged = hypot(dx, dy) > minimumDrag

        switch target {
        case .draw:
            // A step is placed by a click: it goes where the press was.
            if tool == .step {
                var mark = Annotation(kind: .step, start: start, end: start, color: color)
                mark.size = size
                document.annotations.append(mark)
                return mark.id
            }
            guard dragged, let kind = tool.shape else { return nil }
            var mark = Annotation(kind: kind, start: start, end: end, color: color)
            mark.size = size
            document.annotations.append(mark)
            return mark.id

        case .move(let id):
            if dragged { change(id, in: &document) { $0 = $0.moved(dx: dx, dy: dy) } }
            return id

        case .resize(let id, let grip):
            guard dragged else { return id }
            change(id, in: &document) { mark in
                switch grip {
                case .tail: mark.start = end
                case .head: mark.end = end
                case .box(let edges):
                    let rect = SelectionGeometry.resized(
                        mark.bounds(unit: unit), edges: edges, to: end, within: bounds)
                    mark.start = rect.origin
                    mark.end = CGPoint(x: rect.maxX, y: rect.maxY)
                case .textSize:
                    // The label grows with the distance of the pointer from its top.
                    let height = mark.bounds(unit: unit).height
                    let wanted = max(end.y - mark.start.y, 1) / height * mark.size
                    mark.size = min(max(wanted, 0.4), 8)
                }
            }
            return id

        case .cropDraw:
            let rect = EditorRenderer.normalized(start, end)
            if rect.width > minimumDrag * 2, rect.height > minimumDrag * 2 { document.crop = rect }
            // A click outside the area, without dragging a new one, takes the crop away.
            // (No minimum means this is only the preview of a press.)
            else if !dragged, minimumDrag > 0 { document.crop = nil }

        case .cropMove:
            if dragged, let crop = document.crop {
                document.crop = SelectionGeometry.moved(crop, dx: dx, dy: dy, within: bounds)
            }

        case .cropResize(let edges):
            if dragged, let crop = document.crop {
                let rect = SelectionGeometry.resized(crop, edges: edges, to: end, within: bounds)
                if rect.width >= 1, rect.height >= 1 { document.crop = rect }
            }
        }

        return nil
    }

    /// Whether the editor takes a bare key press. Arrow keys arrive marked as numeric pad
    /// and function keys, so only ⌘, ⌥ and ⌃ mean the press belongs to someone else.
    static func isPlainKey(_ modifiers: EventModifiers) -> Bool {
        modifiers.isDisjoint(with: [.command, .option, .control])
    }

    /// With ⇧ held, a box is square, an oval is a circle, and a line or arrow runs at a
    /// multiple of 45°.
    static func constrained(_ end: CGPoint, from start: CGPoint, tool: EditorTool) -> CGPoint {
        let dx = end.x - start.x, dy = end.y - start.y

        switch tool.shape {
        case .rectangle, .ellipse, .highlight, .blur, .cover:
            let side = max(abs(dx), abs(dy))
            return CGPoint(
                x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
        case .line, .arrow:
            let eighth = CGFloat.pi / 4
            let angle = (atan2(dy, dx) / eighth).rounded() * eighth
            let length = hypot(dx, dy)
            return CGPoint(x: start.x + length * cos(angle), y: start.y + length * sin(angle))
        default:
            return end
        }
    }

    static func change(
        _ id: UUID, in document: inout EditorDocument, _ edit: (inout Annotation) -> Void
    ) {
        guard let index = document.annotations.firstIndex(where: { $0.id == id }) else { return }
        edit(&document.annotations[index])
    }
}
