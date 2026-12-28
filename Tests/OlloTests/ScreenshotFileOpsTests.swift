import Foundation
import Testing

@testable import Ollo

@Suite("Screenshot file operations")
struct ScreenshotFileOpsTests {
    func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ollo-ops-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func nameIsCleaned() {
        #expect(ScreenshotFileOps.sanitizedBase("  my shot  ", originalExtension: "png") == "my shot")
        #expect(ScreenshotFileOps.sanitizedBase("a/b:c", originalExtension: "png") == "a-b-c")
        #expect(ScreenshotFileOps.sanitizedBase("../../evil", originalExtension: "png") == "-..-evil")
        #expect(ScreenshotFileOps.sanitizedBase(".hidden", originalExtension: "png") == "hidden")
        #expect(ScreenshotFileOps.sanitizedBase("shot.PNG", originalExtension: "png") == "shot")
        #expect(ScreenshotFileOps.sanitizedBase("   ", originalExtension: "png") == nil)
        #expect(ScreenshotFileOps.sanitizedBase("...", originalExtension: "png") == nil)
    }

    @Test func renameKeepsExtensionAndFolder() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("old.png")
        try Data([1]).write(to: file)

        let renamed = try ScreenshotFileOps.rename(file, to: "new name")
        #expect(renamed.lastPathComponent == "new name.png")
        #expect(renamed.deletingLastPathComponent().path == dir.path)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try Data(contentsOf: renamed) == Data([1]))
    }

    @Test func renameCannotEscapeTheFolder() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("old.png")
        try Data([1]).write(to: file)
        let renamed = try ScreenshotFileOps.rename(file, to: "../../escape")
        #expect(renamed.deletingLastPathComponent().path == dir.path)
    }

    @Test func renameRefusesToOverwrite() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appendingPathComponent("a.png")
        let b = dir.appendingPathComponent("b.png")
        try Data([1]).write(to: a)
        try Data([2]).write(to: b)
        #expect(throws: ScreenshotFileError.self) { try ScreenshotFileOps.rename(a, to: "b") }
        #expect(try Data(contentsOf: b) == Data([2]))
        #expect(FileManager.default.fileExists(atPath: a.path))
    }

    @Test func renameToTheSameNameIsANoOp() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appendingPathComponent("a.png")
        try Data([1]).write(to: a)
        #expect(try ScreenshotFileOps.rename(a, to: "a") == a)
        #expect(throws: ScreenshotFileError.self) { try ScreenshotFileOps.rename(a, to: "  ") }
    }

    @Test func trashMovesTheFileAwayWithoutDeletingTheFolder() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appendingPathComponent("a.png")
        let keep = dir.appendingPathComponent("keep.png")
        try Data([1]).write(to: a)
        try Data([2]).write(to: keep)
        try ScreenshotFileOps.trash(a)
        #expect(!FileManager.default.fileExists(atPath: a.path))
        #expect(FileManager.default.fileExists(atPath: keep.path))
    }
}
