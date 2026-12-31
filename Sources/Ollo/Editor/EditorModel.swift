import CoreGraphics
import Foundation

enum EditorTool: String, CaseIterable, Sendable {
    case rectangle, ellipse, line, arrow, text, step, highlight, blur, cover, crop
}

enum EditorColor: String, CaseIterable, Sendable {
    case red, yellow, green, blue, black, white

    var rgb: (r: CGFloat, g: CGFloat, b: CGFloat) {
        switch self {
        case .red: return (0.95, 0.20, 0.20)
        case .yellow: return (1.00, 0.80, 0.10)
        case .green: return (0.20, 0.75, 0.35)
        case .blue: return (0.20, 0.45, 0.95)
        case .black: return (0.05, 0.05, 0.05)
        case .white: return (1.00, 1.00, 1.00)
        }
    }

    var cgColor: CGColor { CGColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1) }
}

/// One mark on the image. Points are in image pixels, origin top-left,
/// in the coordinate space of the already-rotated image.
struct Annotation: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case rectangle
        case ellipse
        case line
        case arrow
        case text(String)
        /// A numbered circle. Its number is its place among the steps, so deleting one
        /// renumbers the rest.
        case step
        /// A see-through band of colour.
        case highlight
        /// A coarse mosaic. Softens, but a determined reader may recover text from it.
        case blur
        /// A solid block. Nothing under it survives.
        case cover

        /// These change the picture itself, so they go under every other mark.
        var hides: Bool { self == .blur || self == .cover }
    }

    let id: UUID
    var kind: Kind
    var start: CGPoint
    var end: CGPoint
    var color: EditorColor
    /// Line thickness or type size, as a multiple of the normal one.
    var size: CGFloat = 1

    init(kind: Kind, start: CGPoint, end: CGPoint, color: EditorColor) {
        self.id = UUID()
        self.kind = kind
        self.start = start
        self.end = end
        self.color = color
    }
}

extension Annotation {
    /// Whether `point` is on this mark: a box's outline, an arrow's shaft, or a label.
    func hit(_ point: CGPoint, tolerance: CGFloat, unit: CGFloat) -> Bool {
        // A thick line is as easy to grab as it looks.
        let reach = max(tolerance, EditorRenderer.lineWidth(unit: unit) * size / 2)

        switch kind {
        case .step:
            return hypot(point.x - start.x, point.y - start.y)
                <= bounds(unit: unit).width / 2 + tolerance

        case .blur, .cover, .highlight:
            return bounds(unit: unit).insetBy(dx: -tolerance, dy: -tolerance).contains(point)

        case .rectangle:
            let rect = bounds(unit: unit)
            let inner = rect.insetBy(dx: reach, dy: reach)
            return rect.insetBy(dx: -reach, dy: -reach).contains(point)
                && (inner.isNull || !inner.contains(point))

        case .ellipse:
            let rect = bounds(unit: unit)
            guard rect.width > 0, rect.height > 0 else { return false }
            // How far the point is from the curve, measured from the middle outwards.
            let dx = point.x - rect.midX, dy = point.y - rect.midY
            let from = hypot(dx, dy)
            guard from > 0 else { return min(rect.width, rect.height) / 2 <= reach }
            let edge = from / hypot(dx / (rect.width / 2), dy / (rect.height / 2))
            return abs(from - edge) <= reach

        case .line, .arrow:
            let dx = end.x - start.x, dy = end.y - start.y
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared == 0
                ? 0 : min(1, max(0, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
            return hypot(point.x - start.x - t * dx, point.y - start.y - t * dy) <= reach

        case .text:
            return bounds(unit: unit).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }

    func moved(dx: CGFloat, dy: CGFloat) -> Annotation {
        var copy = self
        copy.start = CGPoint(x: start.x + dx, y: start.y + dy)
        copy.end = CGPoint(x: end.x + dx, y: end.y + dy)
        return copy
    }
}

/// Everything the editor changes. The source file is never modified;
/// this is applied to a copy when saving.
struct EditorDocument: Equatable, Sendable {
    var annotations: [Annotation] = []

    /// The number a step mark shows, counting from 1 in the order they were placed.
    func stepNumber(of id: UUID) -> Int? {
        annotations.filter { $0.kind == .step }.firstIndex { $0.id == id }.map { $0 + 1 }
    }
    /// In the rotated image's pixel space, top-left origin.
    var crop: CGRect?
    /// Clockwise quarter turns of the base image (0...3).
    var quarterTurns = 0

    /// Size of the image after rotation.
    static func rotatedSize(_ size: CGSize, quarterTurns: Int) -> CGSize {
        quarterTurns % 2 == 0 ? size : CGSize(width: size.height, height: size.width)
    }

    /// Turns the picture 90° clockwise. `currentSize` is the size before the turn.
    /// Marks and the crop turn with it, so they stay on what they pointed at.
    mutating func rotateClockwise(currentSize: CGSize) {
        func turn(_ p: CGPoint) -> CGPoint { CGPoint(x: currentSize.height - p.y, y: p.x) }

        let unit = EditorRenderer.unit(for: currentSize)
        quarterTurns = (quarterTurns + 1) % 4
        annotations = annotations.map {
            var a = $0
            // Words stay upright, so a label turns about its middle.
            if case .text = a.kind {
                let box = a.bounds(unit: unit)
                let middle = turn(CGPoint(x: box.midX, y: box.midY))
                a.start = CGPoint(x: middle.x - box.width / 2, y: middle.y - box.height / 2)
                a.end = a.start
                return a
            }
            a.start = turn(a.start)
            a.end = turn(a.end)
            return a
        }
        if let crop {
            let a = turn(CGPoint(x: crop.minX, y: crop.minY))
            let b = turn(CGPoint(x: crop.maxX, y: crop.maxY))
            self.crop = CGRect(
                x: min(a.x, b.x), y: min(a.y, b.y),
                width: abs(a.x - b.x), height: abs(a.y - b.y))
        }
    }
}

/// Undo and redo over whole-document snapshots (documents are small).
struct EditorHistory: Sendable {
    private(set) var current: EditorDocument
    private var saved: EditorDocument
    private var undoStack: [EditorDocument] = []
    private var redoStack: [EditorDocument] = []

    init(_ document: EditorDocument = EditorDocument()) {
        current = document
        saved = document
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    /// True when there is something not yet written to a file.
    var isModified: Bool { current != saved }

    mutating func apply(_ change: (inout EditorDocument) -> Void) {
        let before = current
        change(&current)
        guard current != before else { return }
        undoStack.append(before)
        redoStack.removeAll()
    }

    mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(current)
        current = previous
    }

    mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(current)
        current = next
    }

    mutating func markSaved() { saved = current }
}

enum EditorExport {
    /// Writes the edited picture over `url`, in the file's own format. With `keepingOriginal`
    /// the picture being replaced goes to the Trash first, so it can be got back.
    static func overwrite(
        _ image: CGImage, at url: URL, keepingOriginal: Bool,
        trash: (URL) throws -> Void = { try ScreenshotFileOps.trash($0) }
    ) -> Bool {
        let files = FileManager.default
        let format: ImageFormat = url.pathExtension.lowercased() == "png" ? .png : .jpeg
        let work = files.temporaryDirectory.appendingPathComponent("ollo-save-\(UUID().uuidString)")
        defer { try? files.removeItem(at: work) }

        do {
            try files.createDirectory(at: work, withIntermediateDirectories: true)
            let edited = work.appendingPathComponent("edited.\(url.pathExtension)")
            guard format.write(image, to: edited) else { return false }

            if keepingOriginal {
                // Under its own name, so it is recognisable in the Trash.
                let original = work.appendingPathComponent(url.lastPathComponent)
                try files.copyItem(at: url, to: original)
                try trash(original)
            }

            _ = try files.replaceItemAt(url, withItemAt: edited)
            return true
        } catch {
            print("Ollo (EditorModel.swift): could not save over \(url.path): \(error)")
            return false
        }
    }

    /// "name edited.png", then "name edited 2.png" and so on. Never the original.
    static func editedURL(for original: URL, fileManager: FileManager = .default) -> URL {
        let directory = original.deletingLastPathComponent()
        let base = original.deletingPathExtension().lastPathComponent
        var candidate = directory.appendingPathComponent("\(base) edited.png")
        var n = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(base) edited \(n).png")
            n += 1
        }
        return candidate
    }
}
