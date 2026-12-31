import AppKit
import SwiftUI

/// Takes the trackpad and mouse over the preview. It is AppKit because the launcher
/// moves when its background is dragged, and a drag here must move the picture instead.
struct ZoomGestureArea: NSViewRepresentable {
    /// Magnify by a factor about a point, measured from the middle, y downwards.
    let zoom: (CGFloat, CGPoint) -> Void
    let pan: (CGSize) -> Void
    /// Between fitted and magnified, at a point.
    let toggle: (CGPoint) -> Void
    let isZoomed: Bool

    func makeNSView(context: Context) -> Catcher { Catcher() }

    func updateNSView(_ view: Catcher, context: Context) {
        view.handlers = self
        view.window?.invalidateCursorRects(for: view)
    }

    final class Catcher: NSView {
        var handlers: ZoomGestureArea?

        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        private func point(_ event: NSEvent) -> CGPoint {
            let local = convert(event.locationInWindow, from: nil)
            return CGPoint(x: local.x - bounds.midX, y: local.y - bounds.midY)
        }

        /// Pinch.
        override func magnify(with event: NSEvent) {
            handlers?.zoom(1 + event.magnification, point(event))
        }

        /// Two fingers move a magnified picture; with ⌘ held, a scroll wheel magnifies.
        override func scrollWheel(with event: NSEvent) {
            if event.modifierFlags.contains(.command) {
                let step = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1)
                handlers?.zoom(max(0.5, 1 + step), point(event))
            } else if handlers?.isZoomed == true {
                handlers?.pan(CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
            } else {
                super.scrollWheel(with: event)
            }
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { handlers?.toggle(point(event)) }
            if handlers?.isZoomed == true { NSCursor.closedHand.set() }
        }

        override func mouseDragged(with event: NSEvent) {
            handlers?.pan(CGSize(width: event.deltaX, height: event.deltaY))
        }

        override func mouseUp(with event: NSEvent) {
            window?.invalidateCursorRects(for: self)
            if handlers?.isZoomed == true { NSCursor.openHand.set() }
        }

        override func resetCursorRects() {
            if handlers?.isZoomed == true { addCursorRect(bounds, cursor: .openHand) }
        }
    }
}
