import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The one screenshot the user has handed to their AI with "Send to AI". It is a copy made
/// at that moment, as it looked, and it is gone after ten minutes or when Ollo quits.
final class SharedScreenshot: @unchecked Sendable {
    static let shared = SharedScreenshot(
        fileURL: StorageLocation.defaultDirectory.deletingLastPathComponent()
            .appendingPathComponent("shared.png"))

    static let lifetime: TimeInterval = 600

    private let fileURL: URL
    private let lock = NSLock()
    private var sharedAt: Date?

    init(fileURL: URL) {
        self.fileURL = fileURL
        // Nothing is offered that was not sent since Ollo started.
        try? FileManager.default.removeItem(at: fileURL)
    }

    @discardableResult
    func share(_ image: CGImage, at time: Date = Date()) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        sharedAt = nil
        try? FileManager.default.removeItem(at: fileURL)

        guard let data = Self.png(image),
            FileManager.default.createFile(
                atPath: fileURL.path, contents: data, attributes: [.posixPermissions: 0o600])
        else { return false }

        sharedAt = time
        return true
    }

    /// The copy, while it is still on offer.
    func current(at time: Date = Date()) -> URL? {
        lock.lock()
        defer { lock.unlock() }

        guard let sharedAt else { return nil }
        guard time.timeIntervalSince(sharedAt) < Self.lifetime else {
            self.sharedAt = nil
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }

        return fileURL
    }

    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
