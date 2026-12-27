import CoreGraphics
import Testing

@testable import Ollo

/// `displayRelativeRect` must convert AppKit global coordinates (bottom-left origin)
/// into display-relative points with a top-left origin, which is what
/// `SCStreamConfiguration.sourceRect` expects (verified empirically on a single
/// display; see docs/claude_docs/ollo_development_plan.md, Phase 0).
@Suite("RegionSelection geometry")
struct RegionSelectionTests {
    private func relative(display: CGRect, selection: CGRect) -> CGRect {
        RegionSelection(
            displayID: 1,
            displayFrame: display,
            selectionRect: selection
        ).displayRelativeRect
    }

    @Test("Main display at the origin")
    func mainDisplay() {
        let display = CGRect(x: 0, y: 0, width: 1710, height: 1112)
        // Selection 100pt from the left, top edge 112pt below the display's top.
        let rect = relative(display: display, selection: CGRect(x: 100, y: 900, width: 200, height: 100))
        #expect(rect == CGRect(x: 100, y: 112, width: 200, height: 100))
    }

    @Test("Selection touching the top-left corner maps to (0, 0)")
    func topLeftCorner() {
        let display = CGRect(x: 0, y: 0, width: 1710, height: 1112)
        let rect = relative(display: display, selection: CGRect(x: 0, y: 1012, width: 100, height: 100))
        #expect(rect.origin == .zero)
    }

    @Test("Display positioned above the main display")
    func displayAbove() {
        let display = CGRect(x: 0, y: 1112, width: 1920, height: 1080)
        let rect = relative(display: display, selection: CGRect(x: 50, y: 1200, width: 100, height: 100))
        #expect(rect == CGRect(x: 50, y: 892, width: 100, height: 100))
    }

    @Test("Display to the left of the main display has a negative origin")
    func displayLeft() {
        let display = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let rect = relative(display: display, selection: CGRect(x: -1820, y: 980, width: 300, height: 50))
        #expect(rect == CGRect(x: 100, y: 50, width: 300, height: 50))
    }

    @Test("Size is preserved")
    func sizePreserved() {
        let display = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let rect = relative(display: display, selection: CGRect(x: 10, y: 10, width: 333, height: 77))
        #expect(rect.size == CGSize(width: 333, height: 77))
    }
}
