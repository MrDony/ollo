import AppKit
import SwiftUI

/// Lets a screenshot be dragged out of Ollo into another app, as its file. A click still
/// counts as a click.
struct DragSource: NSViewRepresentable {
    let url: URL
    var onClick: () -> Void = {}
    /// Told when a drag starts and ends.
    var onDrag: (Bool) -> Void = { _ in }

    func makeNSView(context: Context) -> Source { Source() }

    func updateNSView(_ view: Source, context: Context) {
        view.drag.url = url
        view.drag.onDrag = onDrag
        view.onClick = onClick
    }

    final class Source: NSView {
        let drag = FileDrag()
        var onClick: () -> Void = {}
        private var press: CGPoint?

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            press = event.locationInWindow
        }

        override func mouseDragged(with event: NSEvent) {
            guard let press, FileDrag.isDrag(from: press, to: event.locationInWindow) else { return }
            self.press = nil
            drag.begin(in: self, with: event)
        }

        override func mouseUp(with event: NSEvent) {
            if press != nil { onClick() }
            press = nil
        }
    }
}

/// One drag of a file out of a view.
final class FileDrag: NSObject, NSDraggingSource {
    var url: URL?
    var onDrag: (Bool) -> Void = { _ in }
    private var faded: (window: NSWindow, ignored: Bool)?

    static func isDrag(from start: CGPoint, to end: CGPoint) -> Bool {
        hypot(end.x - start.x, end.y - start.y) > 4
    }

    @MainActor
    func begin(in view: NSView, with event: NSEvent) {
        guard let url else { return }

        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let at = view.convert(event.locationInWindow, from: nil)
        let picture = NSImage(contentsOf: url)
        let size = picture.map { image -> CGSize in
            let scale = 160 / max(image.size.width, image.size.height, 1)
            return CGSize(width: image.size.width * scale, height: image.size.height * scale)
        } ?? CGSize(width: 64, height: 64)

        item.setDraggingFrame(
            CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2,
                width: size.width, height: size.height),
            contents: picture)

        view.beginDraggingSession(with: [item], event: event, source: self)

        // Out of the way, so the app underneath can be seen and dropped on.
        if let window = view.window {
            faded = (window, window.ignoresMouseEvents)
            window.alphaValue = 0.25
            window.ignoresMouseEvents = true
        }
        onDrag(true)
    }

    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy  // Never a move: the screenshot stays in the library.
    }

    func draggingSession(
        _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
    ) {
        if let faded {
            faded.window.alphaValue = 1
            faded.window.ignoresMouseEvents = faded.ignored
        }
        faded = nil
        onDrag(false)
    }
}
