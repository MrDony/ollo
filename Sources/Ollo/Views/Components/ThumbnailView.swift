// Sources/Ollo/Views/Components/ThumbnailView.swift
import SwiftUI

/// Loads a downscaled image for `url` off the main thread, once per URL.
/// Only views that are actually on screen start a load, so long lists stay cheap.
struct ThumbnailView: View {
    let url: URL
    /// Longest edge, in pixels, of the decoded image.
    let maxPixel: Int
    var contentMode: ContentMode = .fill

    @State private var image: CGImage?
    /// Goes up when this file is written again, so the picture is read again.
    @State private var revision = 0

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        // The previous image stays until the new one arrives, which avoids
        // flicker when arrow-keying through the list.
        .task(id: "\(url.path)#\(revision)#\(maxPixel)") {
            image = await ThumbnailService.thumbnail(for: url, maxPixel: maxPixel)
        }
        // The editor can save over a picture that is already on screen.
        .onReceive(NotificationCenter.default.publisher(for: .olloScreenshotSaved)) { note in
            if (note.object as? URL)?.standardizedFileURL == url.standardizedFileURL {
                revision += 1
            }
        }
    }
}
