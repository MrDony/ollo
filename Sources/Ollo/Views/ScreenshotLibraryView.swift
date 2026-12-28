import AppKit
import SwiftUI

struct ScreenshotLibraryView: View {
    /// True while the name is being typed, so Escape cancels that first.
    @Binding var isEditing: Bool
    @State private var renameText = ""
    @State private var problem: String?
    /// Text recognised in each screenshot, filled in as the index catches up.
    @State private var texts: [URL: String] = [:]
    @State private var unread = 0
    /// Preview magnification; 1 fits the panel.
    @State private var zoom: CGFloat = 1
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
                    screenshotList
                        .frame(width: 260)

                    Divider()

                    previewPanel
                        .frame(maxWidth: .infinity)
                }
            }
        }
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

            NSWorkspace.shared.activateFileViewerSelecting([
                selectedScreenshot.url
            ])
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
            zoom = step == 0 ? 1 : min(4, max(1, step > 0 ? zoom * 2 : zoom / 2))
        }
        .onChange(of: selectedScreenshot?.id) { _, _ in zoom = 1 }
        // Restarts when files are added, removed or renamed.
        .task(id: screenshots.map(\.id)) { await indexText() }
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
            guard !isEditing, let direction = notification.object as? String else { return }

            switch direction {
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
        .frame(maxWidth: CGFloat(AppConfig.shared.window.minWidth))
        .onChange(of: searchQuery) { _, _ in
            pageLimit = config.pageSize
        }
        .task {
            await reloadScreenshots()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(config.title)
                    .font(.title2.bold())

                Text(
                    "\(screenshots.count) screenshots"
                        + (unread > 0 ? " · reading text, \(unread) left" : "")
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            TextField("⌘ F  name or text", text: $searchQuery)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .padding(8)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                .frame(width: 180)

        }
        .padding()
    }

    // MARK: - Screenshot List

    private var screenshotList: some View {
        ScrollViewReader { proxy in
            List(selection: selectedScreenshotID) {
                ForEach(groupedScreenshots, id: \.date) { group in
                    Section {
                        ForEach(group.items) { item in
                            screenshotRow(item.record, isEdit: item.isEdit)
                                .tag(item.id)
                                .id(item.id)
                        }
                    } header: {
                        Text(groupTitle(for: group.date))
                            .font(.caption.weight(.semibold))
                    }
                }
            }
            // need to change the background colour of the list to match the rest of the app
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .listStyle(.sidebar)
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
                        .foregroundStyle(Color(red: 0.62, green: 0.57, blue: 1.0))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .padding(.leading, isEdit ? 16 : 0)
        .contentShape(Rectangle())
        .onAppear {
            // Reaching the last loaded row grows the list by one page.
            if screenshot.id == pagedItems.last?.id {
                pageLimit += config.pageSize
            }
        }
    }

    // MARK: - Preview

    private var previewPanel: some View {
        VStack(spacing: 8) {
            if let selectedScreenshot {
                preview(selectedScreenshot)

                screenshotDetails(selectedScreenshot)

                HStack {
                    Spacer()

                    Button {
                        copyImage(at: selectedScreenshot.url)
                    } label: {
                        Text("⌘C Copy")  // also make this a button
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([
                            selectedScreenshot.url
                        ])
                    } label: {
                        Text("⌘O Finder")  // also make this a button
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        NotificationCenter.default.post(
                            name: .olloOpenEditor, object: selectedScreenshot.url)
                    } label: {
                        Text("⌘E Edit")
                            // need to add a feature later on such that this opens a bigger window in which user
                            // can open a window with the actual screenshot in full screen and user can add
                            // 1. boxes with colours
                            // 2. arrows to point at things
                            // 3. text
                            // 4. crop the screenshot
                            // to sort of give a quick means to edit the screenshot in place
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button { copyText() } label: {
                        Text("⌘T Text").font(.caption).foregroundStyle(.secondary)
                    }
                    Button { beginRename() } label: {
                        Text("⌘N Name").font(.caption).foregroundStyle(.secondary)
                    }
                    Button { trashSelected() } label: {
                        Text("⌘⌫ Trash").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                ContentUnavailableView(
                    config.previewPlaceholder,
                    systemImage: "photo"
                )
            }
        }
        .padding(10)
        .animation(.easeInOut(duration: 0.15), value: selectedScreenshot?.id)
    }

    /// Fits the panel; ⌘+ magnifies, then scroll to look around.
    private func preview(_ screenshot: ScreenshotRecord) -> some View {
        GeometryReader { geo in
            ScrollView(zoom > 1 ? [.horizontal, .vertical] : []) {
                // Decoded at preview size unless magnified; Copy still uses the file.
                ThumbnailView(
                    url: screenshot.url,
                    maxPixel: zoom > 1 ? 4096 : 1600,
                    contentMode: .fit
                )
                .frame(width: geo.size.width * zoom, height: geo.size.height * zoom)
            }
            // Magnify the middle of the picture, not its top left corner.
            .defaultScrollAnchor(.center)
        }
        .background(.black.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .topTrailing) {
            Text(zoom > 1 ? "\(Int(zoom))× · ⌘0 fit" : "⌘+ zoom")
                .font(.caption2)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                .padding(6)
        }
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
                            .stroke(Color(red: 0.52, green: 0.47, blue: 0.95), lineWidth: 1))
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

    private var selectedScreenshotID: Binding<String?> {
        Binding(
            get: { selectedScreenshot?.id },
            set: { newID in
                selectedScreenshot = screenshots.first {
                    $0.id == newID
                }
            }
        )
    }
}
