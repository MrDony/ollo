import CoreGraphics
import Foundation
import Testing

@testable import Ollo

/// Each test presses, drags and releases as a person with a mouse would.
@Suite("Editor interaction")
struct EditorInteractionTests {
    let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)

    @discardableResult
    func drag(
        _ document: inout EditorDocument, _ start: CGPoint, _ end: CGPoint,
        tool: EditorTool = .rectangle, selected: UUID? = nil
    ) -> (target: EditorTarget, selected: UUID?) {
        let target = EditorInteraction.target(
            at: start, tool: tool, document: document, selected: selected, tolerance: 9, unit: 1)
        let chosen = EditorInteraction.apply(
            target, from: start, to: end, to: &document, tool: tool, color: .red, size: 1,
            bounds: bounds, unit: 1, minimumDrag: 4)
        return (target, chosen)
    }

    func box() -> (EditorDocument, UUID) {
        var document = EditorDocument()
        let id = drag(&document, CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 200)).selected!
        return (document, id)
    }

    @Test func drawingSelectsTheNewMark() {
        let (document, id) = box()
        #expect(document.annotations.map(\.id) == [id])
    }

    @Test func aClickDrawsNothing() {
        var document = EditorDocument()
        drag(&document, CGPoint(x: 50, y: 50), CGPoint(x: 51, y: 51))
        #expect(document.annotations.isEmpty)
    }

    @Test func aCornerHandleResizesBothSides() {
        var (document, id) = box()
        drag(&document, CGPoint(x: 300, y: 200), CGPoint(x: 400, y: 260), selected: id)
        #expect(document.annotations.count == 1)
        #expect(document.annotations[0].bounds(unit: 1) == CGRect(x: 100, y: 100, width: 300, height: 160))
    }

    @Test func aSideHandleResizesOneSideOnly() {
        var (document, id) = box()
        drag(&document, CGPoint(x: 100, y: 150), CGPoint(x: 40, y: 500), selected: id)
        #expect(document.annotations[0].bounds(unit: 1) == CGRect(x: 40, y: 100, width: 260, height: 100))
    }

    @Test func draggingTheOutlineMovesTheBox() {
        var (document, id) = box()
        drag(&document, CGPoint(x: 150, y: 100), CGPoint(x: 160, y: 130), selected: id)
        #expect(document.annotations[0].bounds(unit: 1) == CGRect(x: 110, y: 130, width: 200, height: 100))
    }

    @Test func anArrowEndCanBeMovedAlone() {
        var document = EditorDocument()
        let id = drag(&document, CGPoint(x: 10, y: 10), CGPoint(x: 100, y: 10), tool: .arrow).selected!
        drag(&document, CGPoint(x: 100, y: 10), CGPoint(x: 100, y: 90), tool: .arrow, selected: id)
        #expect(document.annotations[0].start == CGPoint(x: 10, y: 10))
        #expect(document.annotations[0].end == CGPoint(x: 100, y: 90))
    }

    @Test func aLabelGrowsByItsHandle() {
        var document = EditorDocument()
        let label = Annotation(
            kind: .text("Hello"), start: CGPoint(x: 50, y: 50), end: CGPoint(x: 50, y: 50), color: .red)
        document.annotations = [label]
        let before = label.bounds(unit: 1)
        drag(
            &document, CGPoint(x: before.maxX, y: before.maxY),
            CGPoint(x: before.maxX, y: 50 + before.height * 2), tool: .text, selected: label.id)
        #expect(abs(document.annotations[0].size - 2) < 0.05)
        #expect(document.annotations[0].bounds(unit: 1).width > before.width * 1.8)
    }

    @Test func theCropCanBeAdjustedAfterwards() {
        var document = EditorDocument()
        drag(&document, CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 400), tool: .crop)
        drag(&document, CGPoint(x: 500, y: 400), CGPoint(x: 600, y: 450), tool: .crop)
        #expect(document.crop == CGRect(x: 100, y: 100, width: 500, height: 350))
        drag(&document, CGPoint(x: 300, y: 250), CGPoint(x: 900, y: 250), tool: .crop)
        #expect(document.crop == CGRect(x: 300, y: 100, width: 500, height: 350))
    }

    @Test func biggerMarksDrawBigger() {
        var document = EditorDocument()
        var label = Annotation(kind: .text("Hi"), start: .zero, end: .zero, color: .red)
        let small = label.bounds(unit: 1)
        label.size = MarkSize.huge.scale
        #expect(label.bounds(unit: 1).height > small.height * 2)
        document.annotations = [label]
        #expect(MarkSize.stepped(from: 1, by: 1) == .large)
        #expect(MarkSize.stepped(from: 1, by: -5) == .small)
    }

    @Test func circlesAndLinesAreDrawnGrabbedAndResized() {
        var document = EditorDocument()
        let oval = drag(&document, CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 200), tool: .ellipse)
            .selected!
        #expect(document.annotations[0].kind == .ellipse)
        // On the curve counts; the empty middle and the empty corner do not.
        #expect(document.annotations[0].hit(CGPoint(x: 200, y: 100), tolerance: 6, unit: 1))
        #expect(!document.annotations[0].hit(CGPoint(x: 200, y: 150), tolerance: 6, unit: 1))
        #expect(!document.annotations[0].hit(CGPoint(x: 104, y: 104), tolerance: 6, unit: 1))
        drag(&document, CGPoint(x: 300, y: 200), CGPoint(x: 340, y: 240), tool: .ellipse, selected: oval)
        #expect(document.annotations[0].bounds(unit: 1) == CGRect(x: 100, y: 100, width: 240, height: 140))

        let line = drag(&document, CGPoint(x: 400, y: 400), CGPoint(x: 600, y: 400), tool: .line).selected!
        #expect(document.annotations[1].kind == .line)
        drag(&document, CGPoint(x: 600, y: 400), CGPoint(x: 600, y: 500), tool: .line, selected: line)
        #expect(document.annotations[1].end == CGPoint(x: 600, y: 500))
    }

    @Test func shiftMakesCirclesAndStraightLines() {
        let start = CGPoint(x: 100, y: 100)
        let square = EditorInteraction.constrained(CGPoint(x: 300, y: 150), from: start, tool: .ellipse)
        #expect(square == CGPoint(x: 300, y: 300))
        let flat = EditorInteraction.constrained(CGPoint(x: 300, y: 110), from: start, tool: .line)
        #expect(abs(flat.y - 100) < 1e-9 && flat.x > 299)
    }

    @Test func circlesAndLinesAreSaved() throws {
        var document = EditorDocument()
        drag(&document, CGPoint(x: 10, y: 10), CGPoint(x: 90, y: 50), tool: .ellipse)
        drag(&document, CGPoint(x: 10, y: 80), CGPoint(x: 90, y: 80), tool: .line)
        let base = TestImages.make(width: 100, height: 100) {
            $0.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            $0.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        }
        let out = try #require(EditorRenderer.render(base: base, document: document))
        let marked = try #require(out.dataProvider?.data) as Data
        #expect(marked != base.dataProvider?.data as Data?)
    }

    @Test func aTurnedLabelStaysOnThePicture() {
        var document = EditorDocument()
        document.annotations = [
            Annotation(kind: .text("Corner"), start: .zero, end: .zero, color: .red)
        ]
        document.rotateClockwise(currentSize: bounds.size)
        let box = document.annotations[0].bounds(unit: 1)
        #expect(box.midX > 500 && box.midX < 600)
    }
}
