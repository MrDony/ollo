import AppKit

enum ClipboardService {
    static func copyImage(at url: URL) throws {
        guard let image = NSImage(contentsOf: url) else {
            throw ClipboardError.imageLoadFailed
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        guard pasteboard.writeObjects([image]) else {
            throw ClipboardError.copyFailed
        }
    }

    private enum ClipboardError: LocalizedError {
        case imageLoadFailed
        case copyFailed

        var errorDescription: String? {
            switch self {
            case .imageLoadFailed:
                "Could not load the screenshot for copying."
            case .copyFailed:
                "Could not copy the screenshot to the clipboard."
            }
        }
    }
}