import AppKit
import Foundation
import Testing

@testable import Ollo

@Suite("Library list and text search")
struct LibraryListTests {
    func record(_ name: String, _ age: TimeInterval) -> ScreenshotRecord {
        ScreenshotRecord(
            url: URL(fileURLWithPath: "/tmp/\(name)"), date: Date(timeIntervalSince1970: 1_000_000 - age),
            fileSize: 1)
    }

    @Test func editNamesPointAtTheirOriginal() {
        #expect(LibraryList.originalBase(of: "shot edited.png") == "shot")
        #expect(LibraryList.originalBase(of: "shot edited 12.png") == "shot")
        #expect(LibraryList.originalBase(of: "shot edited edited.png") == "shot edited")
        #expect(LibraryList.originalBase(of: "shot.png") == nil)
        #expect(LibraryList.originalBase(of: "edited.png") == nil)
    }

    @Test func editsSitUnderTheirOriginal() {
        let items = LibraryList.arranged([
            record("a edited.png", 0), record("b.png", 10), record("a.png", 20),
            record("orphan edited.png", 30), record("a edited edited.png", 40),
        ])
        #expect(items.map(\.record.fileName) == [
            "b.png", "a.png", "a edited.png", "a edited edited.png", "orphan edited.png",
        ])
        #expect(items.map(\.isEdit) == [false, false, true, true, false])
        #expect(items[2].sectionDate == items[1].record.date)
    }

    @Test func sameBaseNameInTwoFormatsListsEverythingOnce() {
        let items = LibraryList.arranged([record("a.png", 0), record("a.jpg", 1), record("a edited.png", 2)])
        #expect(items.count == 3)
        #expect(Set(items.map(\.id)).count == 3)
    }

    @Test func searchCoversNamesAndText() {
        let shot = record("Ollo-1.png", 0)
        #expect(LibraryList.matches(shot, query: "", text: nil))
        #expect(LibraryList.matches(shot, query: "ollo", text: nil))
        #expect(LibraryList.matches(shot, query: "INVOICE", text: "Total\nInvoice 42"))
        #expect(!LibraryList.matches(shot, query: "invoice", text: nil))
        #expect(LibraryList.snippet(in: "Total\n  Invoice 42 ", matching: "invoice") == "Invoice 42")
    }

    @Test func textIndexReadsEachFileOnceAndSurvivesRename() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ollo-index-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("a.png")
        try Data([1, 2, 3]).write(to: file)
        let store = dir.appendingPathComponent("index.json")

        let first = TextIndex(fileURL: store) { _ in "hello" }
        #expect(await first.text(for: file) == "hello")
        await first.save(keeping: [file])
        let mode = try FileManager.default.attributesOfItem(atPath: store.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)

        let renamed = dir.appendingPathComponent("b.png")
        try FileManager.default.moveItem(at: file, to: renamed)
        let second = TextIndex(fileURL: store) { _ in "read again" }
        #expect(await second.text(for: renamed) == "hello")

        await second.save(keeping: [])  // deleted files are forgotten
        let third = TextIndex(fileURL: store) { _ in "fresh" }
        #expect(await third.known(for: [renamed]).isEmpty)
    }

    @Test @MainActor func visionReadsTextFromAnImage() throws {
        let image = TestImages.make(width: 600, height: 160) { context in
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 160))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            NSAttributedString(
                string: "Invoice 4821",
                attributes: [.font: NSFont.systemFont(ofSize: 56), .foregroundColor: NSColor.black]
            ).draw(at: NSPoint(x: 40, y: 50))
            NSGraphicsContext.restoreGraphicsState()
        }
        #expect(try TextRecognizer.text(in: image).contains("Invoice 4821"))
    }
}
