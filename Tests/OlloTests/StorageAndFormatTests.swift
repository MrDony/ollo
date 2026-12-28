import CoreGraphics
import Foundation
import Testing

@testable import Ollo

@Suite("Storage and format")
struct StorageAndFormatTests {
    func freshSettings() -> SettingsStore {
        let name = "ollo-test-\(UUID().uuidString)"
        return SettingsStore(defaults: UserDefaults(suiteName: name)!)
    }

    @Test func defaults() {
        let s = freshSettings()
        #expect(s.imageFormat == .png)
        #expect(s.showsCursor == false)
        #expect(s.screenshotFolder == nil)
    }

    @Test func settingsPersist() {
        let s = freshSettings()
        s.imageFormat = .jpeg
        s.showsCursor = true
        s.screenshotFolder = "/tmp"
        #expect(s.imageFormat == .jpeg && s.showsCursor && s.screenshotFolder == "/tmp")
        s.screenshotFolder = nil
        #expect(s.screenshotFolder == nil)
    }

    @Test func chosenFolderIsUsedWhenItExists() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ollo-loc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = freshSettings()
        s.screenshotFolder = dir.path
        #expect(StorageLocation.directory(settings: s).path == dir.path)
        #expect(StorageLocation.isCustom(settings: s))
    }

    @Test func missingFolderFallsBackToTheDefault() {
        let s = freshSettings()
        s.screenshotFolder = "/definitely/not/here-\(UUID().uuidString)"
        #expect(StorageLocation.directory(settings: s).path == StorageLocation.defaultDirectory.path)
        #expect(!StorageLocation.isCustom(settings: s))
    }

    @Test func aFileIsNotAFolder() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ollo-f-\(UUID().uuidString)")
        try Data([1]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let s = freshSettings()
        s.screenshotFolder = file.path
        #expect(StorageLocation.directory(settings: s).path == StorageLocation.defaultDirectory.path)
    }

    @Test func jpegIsWrittenAndFlattenedOnWhite() throws {
        let transparent = TestImages.transparent(width: 40, height: 30)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ollo-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ImageFormat.jpeg.write(transparent, to: url))
        let size = try #require(TestImages.pixelSize(of: url))
        #expect(size.width == 40 && size.height == 30)
        let data = try Data(contentsOf: url)
        #expect(data.prefix(2) == Data([0xFF, 0xD8]))  // JPEG signature
        let flat = try #require(ImageFormat.flattened(transparent))
        #expect(flat.alphaInfo == .noneSkipLast || flat.alphaInfo == .noneSkipFirst)
    }

    @Test func pngRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ollo-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ImageFormat.png.write(TestImages.content(), to: url))
        #expect(try Data(contentsOf: url).prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
    }

    @Test func libraryAcceptsBothFormats() {
        #expect(ImageFormat.libraryExtensions == ["png", "jpg", "jpeg"])
        #expect(ImageFormat.png.fileExtension == "png" && ImageFormat.jpeg.fileExtension == "jpg")
    }
}
