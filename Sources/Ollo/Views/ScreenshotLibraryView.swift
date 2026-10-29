
import AppKit
import SwiftUI

struct ScreenshotLibraryView: View {
    @State private var screenshots: [ScreenshotRecord] = []
    @State private var selectedScreenshot: ScreenshotRecord?
    @State private var loadError: String?

    private var config: LibrarySettings {
        AppConfig.shared.library
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            if let loadError {
                ContentUnavailableView(
                    config.loadFailureTitle,
                    systemImage: "exclamationmark.triangle",
                    description: Text(loadError)
                )
            } else if screenshots.isEmpty {
                ContentUnavailableView(
                    config.emptyTitle,
                    systemImage: "photo.on.rectangle",
                    description: Text(config.emptyMessage)
                )
            } else {
                HStack(spacing: 0) {
                    thumbnailGrid
                        .frame(minWidth: 300, idealWidth: 360)

                    Divider()

                    previewPanel
                        .frame(minWidth: 300, maxWidth: .infinity)
                }
            }
        }
        .frame(minWidth: CGFloat(AppConfig.shared.window.minWidth), minHeight: 480)
        .task {
            reloadScreenshots()
        }
    }

    private var header: some View {
        HStack {
            Text(config.title)
                .font(.title2.bold())

            Spacer()

            Button(config.refreshButton) {
                reloadScreenshots()
            }
        }
        .padding()
    }

    private var thumbnailGrid: some View {
        ScrollView {
            LazyVGrid(
                columns: [
                    GridItem(.adaptive(minimum: 120), spacing: 12)
                ],
                spacing: 12
            ) {
                ForEach(screenshots) { screenshot in
                    Button {
                        selectedScreenshot = screenshot
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            if let image = NSImage(
                                contentsOf: screenshot.url
                            ) {
                                Image(nsImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 90)
                                    .frame(
                                        maxWidth: .infinity,
                                        maxHeight: 100
                                    )
                                    .background(.quaternary)
                                    .clipShape(
                                        RoundedRectangle(cornerRadius: 8)
                                    )
                            }

                            Text(screenshot.fileName)
                                .font(.caption)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(6)
                        .background {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(
                                    selectedScreenshot?.id == screenshot.id
                                        ? Color.accentColor.opacity(0.16)
                                        : Color.clear
                                )
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
    }

    private var previewPanel: some View {
        VStack(spacing: 14) {
            if let selectedScreenshot,
                let image = NSImage(contentsOf: selectedScreenshot.url)
            {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(alignment: .leading, spacing: 5) {
                    Text(selectedScreenshot.fileName)
                        .font(.headline)
                        .lineLimit(2)

                    Text(
                        "\(config.dateLabel): "
                            + selectedScreenshot.date.formatted(
                                date: .abbreviated,
                                time: .shortened
                            )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Text(
                        "\(config.fileSizeLabel): "
                            + ByteCountFormatter.string(
                                fromByteCount: Int64(
                                    selectedScreenshot.fileSize
                                ),
                                countStyle: .file
                            )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack {
                    Button(config.copyButton) {
                        copyImage(at: selectedScreenshot.url)
                    }

                    Button(config.revealButton) {
                        NSWorkspace.shared.activateFileViewerSelecting([
                            selectedScreenshot.url
                        ])
                    }
                }
            } else {
                ContentUnavailableView(
                    config.previewPlaceholder,
                    systemImage: "photo"
                )
            }
        }
        .padding()
    }

    private func reloadScreenshots() {
        do {
            screenshots = try ScreenshotLibraryService.loadScreenshots()
            loadError = nil

            if let selectedScreenshot,
                !screenshots.contains(where: { $0.id == selectedScreenshot.id })
            {
                self.selectedScreenshot = nil
            }
        } catch {
            screenshots = []
            selectedScreenshot = nil
            loadError = error.localizedDescription
        }
    }

    private func copyImage(at url: URL) {
        guard let image = NSImage(contentsOf: url) else {
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }
}
