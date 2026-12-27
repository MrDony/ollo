import CoreGraphics
import Testing

@testable import Ollo

@Suite("SelectionGeometry")
struct SelectionGeometryTests {
    private let bounds = CGRect(x: 0, y: 0, width: 1710, height: 1112)

    private func rect(_ start: CGPoint, _ end: CGPoint) -> CGRect {
        SelectionGeometry.rect(from: start, to: end, within: bounds)
    }

    @Test("Drag in each of the four directions gives the same rectangle")
    func allDirections() {
        let expected = CGRect(x: 100, y: 200, width: 300, height: 150)

        #expect(rect(CGPoint(x: 100, y: 200), CGPoint(x: 400, y: 350)) == expected)  // up-right
        #expect(rect(CGPoint(x: 400, y: 350), CGPoint(x: 100, y: 200)) == expected)  // down-left
        #expect(rect(CGPoint(x: 100, y: 350), CGPoint(x: 400, y: 200)) == expected)  // down-right
        #expect(rect(CGPoint(x: 400, y: 200), CGPoint(x: 100, y: 350)) == expected)  // up-left
    }

    @Test("Dragging past every edge clamps to the display")
    func clampsToBounds() {
        let r = rect(CGPoint(x: 500, y: 500), CGPoint(x: 99999, y: 99999))
        #expect(r == CGRect(x: 500, y: 500, width: 1210, height: 612))

        let r2 = rect(CGPoint(x: 500, y: 500), CGPoint(x: -99999, y: -99999))
        #expect(r2 == CGRect(x: 0, y: 0, width: 500, height: 500))
    }

    @Test("Starting outside the display clamps the start too")
    func startOutside() {
        let r = rect(CGPoint(x: -50, y: -50), CGPoint(x: 100, y: 100))
        #expect(r == CGRect(x: 0, y: 0, width: 100, height: 100))
    }

    @Test("Coordinates snap to whole points")
    func snapsToWholePoints() {
        let r = rect(CGPoint(x: 10.4, y: 20.6), CGPoint(x: 110.4, y: 120.6))
        #expect(r == CGRect(x: 10, y: 21, width: 100, height: 100))
    }

    @Test("A zero-length drag is empty and too small")
    func zeroDrag() {
        let r = rect(CGPoint(x: 300, y: 300), CGPoint(x: 300, y: 300))
        #expect(r.isEmpty)
        #expect(!SelectionGeometry.isLargeEnough(r))
    }

    @Test("Minimum size applies to both axes")
    func minimumSize() {
        #expect(SelectionGeometry.isLargeEnough(CGRect(x: 0, y: 0, width: 4, height: 4)))
        #expect(!SelectionGeometry.isLargeEnough(CGRect(x: 0, y: 0, width: 3, height: 500)))
        #expect(!SelectionGeometry.isLargeEnough(CGRect(x: 0, y: 0, width: 500, height: 3)))
    }

    @Test("Works for a display with a non-zero origin")
    func offsetBounds() {
        let offset = CGRect(x: 1710, y: 0, width: 1920, height: 1080)
        let r = SelectionGeometry.rect(
            from: CGPoint(x: 1700, y: 10),
            to: CGPoint(x: 1800, y: 110),
            within: offset
        )
        #expect(r == CGRect(x: 1710, y: 10, width: 90, height: 100))
    }
}
