import Foundation

struct ScreenshotRecord: Identifiable {
    let url: URL
    let date: Date
    let fileSize: Int

    var id: String {
        url.standardizedFileURL.absoluteString
    }

    var fileName: String {
        url.lastPathComponent
    }
}