import AppKit
import SwiftUI

struct ScreenshotLibraryView: View {
    /// True while the name is being typed, so Escape cancels that first.
    @Binding var isEditing: Bool
    @Environment(\.railFocused) private var railFocused
    @State private var renameText = ""
    @State private var problem: String?
    /// Text recognised in each screenshot, filled in as the index catches up.
    @State private var texts: [URL: String] = [:]
    @State private var unread = 0
    @State private var zoom = PreviewZoom()
    /// What zooming needs to know: the picture's shape and the room it is shown in.
    @State private var pictureSize: CGSize = .zero
    @State private var previewSize: CGSize = .zero
    @FocusState private var renameFocused: Bool
    @State private var screenshots: [ScreenshotRecord] = []
    @State private var selectedScreenshot: ScreenshotRecord?
    @State private var loadError: String?
    @FocusState private var isSearchFocused: Bool
    @State private var searchQuery = ""
    @State private var pageLimit = AppConfig.shared.library.pageSize

    private var config: LibrarySettings {
        AppConfig.shared.library
    }

    /// Matches by name or text, with edited copies under their originals.
    private var visibleItems: [LibraryList.Item] {
        LibraryList.arranged(
            screenshots.filter {
                LibraryList.matches($0, query: searchQuery, text: texts[$0.url])
            })
    }

    /// Only the first `pageLimit` matches are built; the list grows on scroll.
    private var pagedItems: [LibraryList.Item] {
        Array(visibleItems.prefix(pageLimit))
    }

    private var groupedScreenshots: [(date: Date, items: [LibraryList.Item])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: pagedItems) { calendar.startOfDay(for: $0.sectionDate) }

        return groups
            .map { (date: $0.key, items: $0.value) }
            .sorted { $0.date > $1.date }
    }

    /// Reads the text of screenshots not yet indexed, newest first. Leaving the library stops it.
    private func indexText() async {
        let urls = screenshots.map(\.url)
        // Empty until loaded: saving then would forget every file already read.
        guard !urls.isEmpty else { return }
        let known = await TextIndex.shared.known(for: urls)
        texts = known

        let missing = urls.filter { known[$0] == nil }
        unread = missing.count

        for (count, url) in missing.enumerated() {
            if Task.isCancelled { break }
            if let text = await TextIndex.shared.text(for: url) { texts[url] = text }
            unread = missing.count - count - 1
            if (count + 1).isMultiple(of: 20) { await TextIndex.shared.save(keeping: urls) }
        }

        await TextIndex.shared.save(keeping: urls)
    }

    private var content: some View {
        Group {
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
                HStack(spacing: 14) {
                    VStack(spacing: 10) {
                        header
                        screenshotList
                    }
                    .frame(width: 260)

                    Rectangle()
                        .fill(Theme.line)
                        .frame(width: 1)

                    previewPanel
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(
            NotificationCenter.default.publisher(for: .olloCopySelectedScreenshot)
        ) { _ in
            guard let selectedScreenshot else { return }
            print(
                "Ollo (ScreenshotLibraryView.swift): Copying selected screenshot: \(selectedScreenshot.fileName)"
            )
            copyImage(at: selectedScreenshot.url)
        }.onReceive(
            NotificationCenter.default.publisher(
                for: .olloOpenSelectedScreenshot
            )
        ) { _ in
            guard let selectedScreenshot else { return }

            ExternalApp.reveal(selectedScreenshot.url)
        }
    }

    var body: some View {
        content
        .onReceive(
            NotificationCenter.default.publisher(for: .olloScreenshotSaved)
        ) { _ in
            Task { await reloadScreenshots() }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloCopySelectedText)
        ) { _ in copyText() }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloZoomPreview)
        ) { note in
            guard let step = note.object as? Int else { return }
            if step == 0 { zoom = PreviewZoom() } else { magnify(by: step > 0 ? 2 : 0.5) }
        }
        .onChange(of: selectedScreenshot?.id) { _, _ in zoom = PreviewZoom() }
        // Restarts when files are added, removed or renamed.
        .task(id: screenshots.map(\.id)) { await indexText() }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloSendSelectedScreenshot)
        ) { _ in sendToAI() }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloTrashSelectedScreenshot)
        ) { _ in trashSelected() }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloRenameSelectedScreenshot)
        ) { _ in beginRename() }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloConfirmSelection)
        ) { _ in if isEditing { commitRename() } }
        .onChange(of: isEditing) { _, editing in
            if !editing { problem = nil }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloEditSelectedScreenshot)
        ) { _ in
            guard let selectedScreenshot else { return }
            NotificationCenter.default.post(name: .olloOpenEditor, object: selectedScreenshot.url)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloNavigateSelection)
        ) { notification in
            guard !isEditing, !railFocused, let direction = notification.object as? String
            else { return }

            switch direction {
            case AppConfig.shared.controls.directionLeft where !isSearchFocused:
                NotificationCenter.default.post(name: .olloFocusRail, object: nil)

            case AppConfig.shared.controls.directionDown:
                moveSelection(1)

            case AppConfig.shared.controls.directionUp:
                moveSelection(-1)

            default:
                break
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloFocusLibrarySearch)
        ) { _ in
            isSearchFocused = true
        }
        .onChange(of: searchQuery) { _, _ in
            pageLimit = config.pageSize
        }
        .task {
            await reloadScreenshots()
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScreenTitle(
                title: "Your library",
                detail: unread > 0
                    ? "reading text, \(unread) left"
                    : "\(screenshots.count) screenshot\(screenshots.count == 1 ? "" : "s")")

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)

                TextField("Name or text in picture", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($isSearchFocused)

                KeyCap(key: "⌘F")
            }
            .padding(.leading, 12)
            .padding(.trailing, 5)
            .frame(height: 32)
            .background(Theme.deep.opacity(0.35), in: RoundedRectangle(cornerRadius: Theme.smallRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.smallRadius)
                    .strokeBorder(isSearchFocused ? Theme.focus : Theme.outline, lineWidth: 1))
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Screenshot List

    private var screenshotList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(groupedScreenshots, id: \.date) { group in
                        Text(groupTitle(for: group.date).uppercased())
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(1.1)
                            .foregroundStyle(Theme.muted)
                            .padding(.horizontal, 8)
                            .padding(.top, 8)

                        ForEach(group.items) { item in
                            screenshotRow(item.record, isEdit: item.isEdit)
                                .id(item.id)
                        }
                    }
                }
                .padding(1)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selectedScreenshot?.id) { _, newID in
                guard let newID else { return }
                proxy.scrollTo(newID, anchor: .center)
            }
        }
    }

    private func screenshotRow(
        _ screenshot: ScreenshotRecord,
        isEdit: Bool
    ) -> some View {
        HStack(spacing: 10) {
            ThumbnailView(url: screenshot.url, maxPixel: 192)
            .frame(width: 64, height: 48)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 4) {
                Text(screenshot.fileName)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(2)

                Text(
                    (isEdit ? "Edited · " : "")
                        + screenshot.date.formatted(date: .omitted, time: .shortened)
                )
                .font(.caption2)
                .foregroundStyle(.secondary)

                if let text = texts[screenshot.url],
                    let snippet = LibraryList.snippet(in: text, matching: searchQuery)
                {
                    Text(snippet)
                        .font(.caption2)
                        .foregroundStyle(Theme.focus)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(6)
        .padding(.leading, isEdit ? 16 : 0)
        .background(
            SelectionBackground(
                isSelected: screenshot.id == selectedScreenshot?.id, radius: 12))
        .contentShape(Rectangle())
        .overlay { DragSource(url: screenshot.url) { selectedScreenshot = screenshot } }
        .onAppear {
            // Reaching the last loaded row grows the list by one page.
            if screenshot.id == pagedItems.last?.id {
                pageLimit += config.pageSize
            }
        }
    }

    // MARK: - Preview

    private var previewPanel: some View {
        VStack(spacing: 10) {
            if let selectedScreenshot {
                preview(selectedScreenshot)
                    .overlay(alignment: .bottom) { toolbar(selectedScreenshot).padding(10) }

                screenshotDetails(selectedScreenshot)
            } else {
                ContentUnavailableView(
                    config.previewPlaceholder,
                    systemImage: "photo"
                )
            }
        }
        .animation(.easeInOut(duration: 0.15), value: selectedScreenshot?.id)
    }

    /// The actions for the selected screenshot, floating over its picture.
    private func toolbar(_ screenshot: ScreenshotRecord) -> some View {
        HStack(spacing: 2) {
            tool("Copy", "doc.on.doc", "⌘C") { copyImage(at: screenshot.url) }
            tool("Finder", "folder", "⌘O") { ExternalApp.reveal(screenshot.url) }
            tool("Edit", "pencil", "⌘E") {
                NotificationCenter.default.post(name: .olloOpenEditor, object: screenshot.url)
            }
            tool("Text", "text.viewfinder", "⌘T") { copyText() }
            tool("Send to AI", "sparkles", "⌘↵") { sendToAI() }
            tool("Name", "character.cursor.ibeam", "⌘N") { beginRename() }
            tool("Trash", "trash", "⌘⌫") { trashSelected() }
        }
        .padding(5)
        .background(Theme.ink.opacity(0.92), in: Capsule())
        .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
    }

    private func tool(
        _ title: String, _ symbol: String, _ keys: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(height: 16)

                Text(keys)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.muted)
            }
            .frame(width: 46, height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(title)  \(keys)")
        .accessibilityLabel(title)
    }

    private func magnify(by factor: CGFloat, at point: CGPoint = .zero) {
        zoom.zoom(by: factor, at: point, picture: pictureSize, view: previewSize)
    }

    /// Fits the panel. Pinch or ⌘+ magnifies; drag to look around.
    private func preview(_ screenshot: ScreenshotRecord) -> some View {
        GeometryReader { geo in
            // Decoded at preview size unless magnified; Copy still uses the file.
            ThumbnailView(
                url: screenshot.url,
                maxPixel: zoom.isZoomed ? 4096 : 1600,
                contentMode: .fit
            )
            .frame(width: geo.size.width, height: geo.size.height)
            .scaleEffect(zoom.scale)
            .offset(zoom.offset)
            .allowsHitTesting(false)
            .onAppear { previewSize = geo.size }
            .onChange(of: geo.size) { _, size in previewSize = size }
        }
        .overlay {
            ZoomGestureArea(
                zoom: { magnify(by: $0, at: $1) },
                pan: { zoom.pan(by: $0, picture: pictureSize, view: previewSize) },
                toggle: { point in
                    if zoom.isZoomed { zoom = PreviewZoom() } else { magnify(by: 2.5, at: point) }
                },
                isZoomed: zoom.isZoomed, file: screenshot.url)
        }
        .background(.black.opacity(0.28))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        .overlay(alignment: .topTrailing) {
            Text(zoom.isZoomed ? String(format: "%.1f× · ⌘0 fit", zoom.scale) : "pinch to zoom · drag to share")
                .font(.caption2)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                .padding(6)
                .allowsHitTesting(false)
        }
        .task(id: screenshot.url) { pictureSize = ThumbnailService.pixelSize(of: screenshot.url) }
    }

    private func screenshotDetails(
        _ screenshot: ScreenshotRecord
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if isEditing {
                TextField("Name", text: $renameText)
                    .textFieldStyle(.plain)
                    .font(.headline)
                    .focused($renameFocused)
                    .padding(6)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Theme.focus, lineWidth: 1))
                if let problem {
                    Text(problem).font(.caption).foregroundStyle(.red.opacity(0.9))
                } else {
                    Text("↵ save · esc cancel").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(screenshot.fileName)
                    .font(.headline)
                    .lineLimit(1)
            }

            Text(
                "\(config.dateLabel): "
                    + screenshot.date.formatted(
                        date: .abbreviated,
                        time: .shortened
                    )
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            Text(
                "\(config.fileSizeLabel): "
                    + ByteCountFormatter.string(
                        fromByteCount: Int64(screenshot.fileSize),
                        countStyle: .file
                    )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Helpers

    private func groupTitle(for date: Date) -> String {
        let calendar = Calendar.current

        if calendar.isDateInToday(date) {
            return "Today"
        }

        if calendar.isDateInYesterday(date) {
            return "Yesterday"
        }

        return date.formatted(
            date: .abbreviated,
            time: .omitted
        )
    }

    private func reloadScreenshots() async {
        do {
            // Directory scan and file attributes run off the main thread.
            let loaded = try await Task.detached(priority: .userInitiated) {
                try ScreenshotLibraryService.loadScreenshots()
            }.value

            screenshots = loaded
            loadError = nil

            if let selectedScreenshot,
                !screenshots.contains(where: {
                    $0.id == selectedScreenshot.id
                })
            {
                self.selectedScreenshot = nil
            }

            if self.selectedScreenshot == nil {
                self.selectedScreenshot = screenshots.first
            }
        } catch {
            screenshots = []
            selectedScreenshot = nil
            loadError = error.localizedDescription
        }
    }

    private func copyText() {
        guard let current = selectedScreenshot else { return }
        Task {
            let text = await TextIndex.shared.text(for: current.url) ?? ""
            guard !text.isEmpty else {
                GeneralUtils.generateToast(
                    title: "No text found", message: current.fileName, type: "info")
                return
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            GeneralUtils.generateToast(
                title: "Text copied", message: current.fileName, type: "success")
        }
    }

    private func sendToAI() {
        guard !isEditing, let current = selectedScreenshot,
            let source = CGImageSourceCreateWithURL(current.url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return }
        GeneralUtils.sendToAI(image, name: current.fileName)
    }

    private func beginRename() {
        guard let selectedScreenshot, !isEditing else { return }
        renameText = selectedScreenshot.url.deletingPathExtension().lastPathComponent
        problem = nil
        isEditing = true
        DispatchQueue.main.async { renameFocused = true }
    }

    private func commitRename() {
        guard let current = selectedScreenshot else { return }
        do {
            let newURL = try ScreenshotFileOps.rename(current.url, to: renameText)
            if let index = screenshots.firstIndex(where: { $0.id == current.id }) {
                let renamed = ScreenshotRecord(url: newURL, date: current.date, fileSize: current.fileSize)
                screenshots[index] = renamed
                selectedScreenshot = renamed
            }
            problem = nil
            isEditing = false
        } catch {
            problem = error.localizedDescription
        }
    }

    private func trashSelected() {
        guard !isEditing, let current = selectedScreenshot,
            let index = screenshots.firstIndex(where: { $0.id == current.id })
        else { return }
        do {
            try ScreenshotFileOps.trash(current.url)
        } catch {
            GeneralUtils.generateToast(
                title: "Couldn't move to Trash", message: error.localizedDescription, type: "error")
            return
        }
        screenshots.remove(at: index)
        // Select the one that took its place, or the last one.
        selectedScreenshot = screenshots.isEmpty ? nil : screenshots[min(index, screenshots.count - 1)]
        GeneralUtils.generateToast(
            title: "Moved to Trash", message: current.fileName, type: "info")
    }

    private func copyImage(at url: URL) {
        guard let image = NSImage(contentsOf: url) else {
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
        // create toast using the function in GeneralUtils.swift
        GeneralUtils.generateToast(
            title: "Copied to clipboard",
            message: url.lastPathComponent,
            thumbnailUrl: url,
            type: "success"
        )

    }

    private func moveSelection(_ offset: Int) {
        let visibleScreenshots = visibleItems.map(\.record)

        guard !visibleScreenshots.isEmpty else {
            selectedScreenshot = nil
            return
        }

        let currentIndex =
            visibleScreenshots.firstIndex {
                $0.id == selectedScreenshot?.id
            } ?? 0

        let nextIndex = min(
            max(currentIndex + offset, 0),
            visibleScreenshots.count - 1
        )

        // Keyboard navigation can outrun the loaded page.
        if nextIndex >= pageLimit {
            pageLimit = nextIndex + config.pageSize
        }

        selectedScreenshot = visibleScreenshots[nextIndex]
    }

}
