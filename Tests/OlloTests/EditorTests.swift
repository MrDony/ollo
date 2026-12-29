import CoreGraphics
import Foundation
import Testing

@testable import Ollo

@Suite("Editor")
struct EditorTests {
    /// RGBA of one pixel, top-left origin.
    func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int, a: Int) {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &data, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let i = (y * image.width + x) * 4
        return (Int(data[i]), Int(data[i + 1]), Int(data[i + 2]), Int(data[i + 3]))
    }

    /// White 100×60 with a pure red 10×10 block in the top-left corner.
    func marked() -> CGImage {
        TestImages.make(width: 100, height: 60) {
            $0.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            $0.fill(CGRect(x: 0, y: 0, width: 100, height: 60))
            $0.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            $0.fill(CGRect(x: 0, y: 50, width: 10, height: 10))  // bottom-left origin: top-left block
        }
    }

    @Test func untouchedDocumentRendersTheSamePicture() throws {
        let out = try #require(EditorRenderer.render(base: marked(), document: EditorDocument()))
        #expect(out.width == 100 && out.height == 60)
        #expect(pixel(out, 5, 5).r > 240 && pixel(out, 5, 5).g < 60)
        #expect(pixel(out, 50, 30).g == 255)
    }

    @Test func rotationMovesTheCornerClockwise() throws {
        var doc = EditorDocument()
        doc.rotateClockwise(currentSize: CGSize(width: 100, height: 60))
        let out = try #require(EditorRenderer.render(base: marked(), document: doc))
        #expect(out.width == 60 && out.height == 100)
        // top-left goes to top-right
        #expect(pixel(out, 55, 5).g < 60)
        #expect(pixel(out, 5, 5).g > 240)
    }

    @Test func fourTurnsAreTheIdentity() throws {
        var doc = EditorDocument()
        var size = CGSize(width: 100, height: 60)
        for _ in 0..<4 {
            doc.rotateClockwise(currentSize: size)
            size = CGSize(width: size.height, height: size.width)
        }
        #expect(doc.quarterTurns == 0)
        let out = try #require(EditorRenderer.render(base: marked(), document: doc))
        #expect(out.width == 100 && pixel(out, 5, 5).g < 60)
    }

    @Test func marksAndCropTurnWithThePicture() {
        var doc = EditorDocument()
        doc.annotations = [Annotation(kind: .rectangle, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 10, y: 10), color: .red)]
        doc.crop = CGRect(x: 0, y: 0, width: 20, height: 10)
        doc.rotateClockwise(currentSize: CGSize(width: 100, height: 60))
        #expect(doc.annotations[0].start == CGPoint(x: 60, y: 0))
        #expect(doc.annotations[0].end == CGPoint(x: 50, y: 10))
        #expect(doc.crop == CGRect(x: 50, y: 0, width: 10, height: 20))
    }

    @Test func rectangleDrawsItsColourOnTheEdge() throws {
        var doc = EditorDocument()
        doc.annotations = [Annotation(kind: .rectangle, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 80, y: 50), color: .blue)]
        let out = try #require(EditorRenderer.render(base: marked(), document: doc))
        let edge = pixel(out, 50, 20)
        #expect(edge.b > 200 && edge.r < 100)
        #expect(pixel(out, 50, 35).r == 255)  // inside stays untouched
    }

    @Test func arrowAndTextLeaveMarks() throws {
        var doc = EditorDocument()
        doc.annotations = [
            Annotation(kind: .arrow, start: CGPoint(x: 20, y: 40), end: CGPoint(x: 80, y: 40), color: .green),
            Annotation(kind: .text("Hi"), start: CGPoint(x: 10, y: 10), end: CGPoint(x: 10, y: 10), color: .black),
        ]
        let out = try #require(EditorRenderer.render(base: marked(), document: doc))
        #expect(pixel(out, 50, 40).r < 100)  // arrow shaft
        var dark = 0
        for x in 10..<40 { for y in 10..<30 where pixel(out, x, y).r < 120 { dark += 1 } }
        #expect(dark > 5)
    }

    @Test func cropIsExactAndClamped() throws {
        var doc = EditorDocument()
        doc.crop = CGRect(x: 10, y: 10, width: 50, height: 40)
        #expect(try #require(EditorRenderer.render(base: marked(), document: doc)).width == 50)
        doc.crop = CGRect(x: 90, y: 50, width: 100, height: 100)
        let clamped = try #require(EditorRenderer.render(base: marked(), document: doc))
        #expect(clamped.width == 10 && clamped.height == 10)
    }

    @Test func cropAppliesAfterMarks() throws {
        var doc = EditorDocument()
        doc.annotations = [Annotation(kind: .rectangle, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 100, y: 60), color: .blue)]
        doc.crop = CGRect(x: 50, y: 30, width: 30, height: 20)
        let out = try #require(EditorRenderer.render(base: marked(), document: doc))
        #expect(out.width == 30 && pixel(out, 15, 10).b == 255 && pixel(out, 15, 10).r == 255)
    }

    @Test func marksCanBeGrabbedWhereTheyAreDrawn() {
        let box = Annotation(kind: .rectangle, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 90, y: 90), color: .red)
        #expect(box.hit(CGPoint(x: 10, y: 50), tolerance: 4, unit: 1))
        #expect(!box.hit(CGPoint(x: 50, y: 50), tolerance: 4, unit: 1))  // empty middle
        let arrow = Annotation(kind: .arrow, start: .zero, end: CGPoint(x: 100, y: 100), color: .red)
        #expect(arrow.hit(CGPoint(x: 50, y: 52), tolerance: 4, unit: 1))
        #expect(!arrow.hit(CGPoint(x: 50, y: 70), tolerance: 4, unit: 1))
        let label = Annotation(kind: .text("Hello"), start: CGPoint(x: 10, y: 10), end: CGPoint(x: 10, y: 10), color: .red)
        #expect(label.hit(CGPoint(x: 30, y: 20), tolerance: 2, unit: 1))
        #expect(box.moved(dx: 5, dy: -5).start == CGPoint(x: 15, y: 5))
    }

    @Test func historyUndoRedo() {
        var h = EditorHistory()
        #expect(!h.canUndo && !h.isModified)
        h.apply { $0.annotations.append(Annotation(kind: .rectangle, start: .zero, end: CGPoint(x: 5, y: 5), color: .red)) }
        h.apply { $0.crop = CGRect(x: 0, y: 0, width: 9, height: 9) }
        #expect(h.isModified && h.current.annotations.count == 1 && h.current.crop != nil)
        h.undo()
        #expect(h.current.crop == nil && h.current.annotations.count == 1)
        h.undo()
        #expect(h.current.annotations.isEmpty && !h.canUndo)
        h.redo()
        #expect(h.current.annotations.count == 1)
        h.undo()
        h.apply { $0.crop = CGRect(x: 1, y: 1, width: 5, height: 5) }
        #expect(!h.canRedo)  // a new change drops the redo trail
    }

    @Test func noopChangeIsNotAnUndoStep() {
        var h = EditorHistory()
        h.apply { _ in }
        #expect(!h.canUndo)
    }

    @Test func savedStateIsNotModified() {
        var h = EditorHistory()
        h.apply { $0.quarterTurns = 1 }
        h.markSaved()
        #expect(!h.isModified)
        h.undo()
        #expect(h.isModified)
    }

    @Test func editedCopyNeverOverwritesTheOriginalOrAnEarlierEdit() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ollo-edit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let original = dir.appendingPathComponent("shot.png")
        try Data([1]).write(to: original)

        let first = EditorExport.editedURL(for: original)
        #expect(first.lastPathComponent == "shot edited.png")
        try Data([2]).write(to: first)
        let second = EditorExport.editedURL(for: original)
        #expect(second.lastPathComponent == "shot edited 2.png")
        #expect(try Data(contentsOf: original) == Data([1]))
    }

    @Test func savingInPlaceReplacesThePictureAndKeepsTheOldOne() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ollo-over-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let shot = dir.appendingPathComponent("shot.jpg")
        #expect(ImageFormat.jpeg.write(marked(), to: shot))
        let before = try Data(contentsOf: shot)

        var document = EditorDocument()
        document.crop = CGRect(x: 0, y: 0, width: 40, height: 30)
        let edited = try #require(EditorRenderer.render(base: marked(), document: document))

        var kept: (name: String, data: Data)?
        #expect(
            EditorExport.overwrite(edited, at: shot, keepingOriginal: true) {
                kept = ($0.lastPathComponent, try Data(contentsOf: $0))
            })

        #expect(kept?.name == "shot.jpg" && kept?.data == before)
        let size = try #require(TestImages.pixelSize(of: shot))
        #expect(size.width == 40 && size.height == 30)
        // Still a JPEG, and nothing else left in the folder.
        #expect(try Data(contentsOf: shot).starts(with: [0xFF, 0xD8]))
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["shot.jpg"])
    }

    @Test func savedPNGHasTheEditedSize() throws {
        var doc = EditorDocument()
        doc.crop = CGRect(x: 0, y: 0, width: 40, height: 30)
        let out = try #require(EditorRenderer.render(base: marked(), document: doc))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ollo-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(EditorRenderer.writePNG(out, to: url))
        let size = try #require(TestImages.pixelSize(of: url))
        #expect(size.width == 40 && size.height == 30)
    }
}
