import AppKit
import SwiftUI

struct ScreenshotLibraryView: View {
    /// True while the name is being typed, so Escape cancels that first.
    @Binding var isEditing: Bool
    @State private var renameText = ""
    @State private var problem: String?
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

    /// Only the first `pageLimit` matches are built; the list grows on scroll.
    private var pagedScreenshots: [ScreenshotRecord] {
        Array(filteredScreenshots.prefix(pageLimit))
    }

    private var groupedScreenshots: [(date: Date, screenshots: [ScreenshotRecord])] {
        let calendar = Calendar.current

        let groups = Dictionary(grouping: pagedScreenshots) {
            calendar.startOfDay(for: $0.date)
        }

        return
            groups
            .map { (date: $0.key, screenshots: $0.value) }
            .sorted { $0.date > $1.date }
    }

    private var filteredScreenshots: [ScreenshotRecord] {
        guard !searchQuery.isEmpty else { return screenshots }

        return screenshots.filter {
            $0.fileName.localizedCaseInsensitiveContains(searchQuery)
        }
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
        .onReceive(
            NotificationCenter.default.publisher(for: .olloScreenshotSaved)
        ) { _ in
            Task { await reloadScreenshots() }
        }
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

                Text("\(screenshots.count) screenshots")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            TextField("⌘ F", text: $searchQuery)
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
                        ForEach(group.screenshots) { screenshot in
                            screenshotRow(screenshot)
                                .tag(screenshot.id)
                                .id(screenshot.id)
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
        _ screenshot: ScreenshotRecord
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

                Text(screenshot.date.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onAppear {
            // Reaching the last loaded row grows the list by one page.
            if screenshot.id == pagedScreenshots.last?.id {
                pageLimit += config.pageSize
            }
        }
    }

    // MARK: - Preview

    private var previewPanel: some View {
        VStack(spacing: 8) {
            if let selectedScreenshot {
                // Decoded at preview size, not full resolution; Copy still uses the file.
                ThumbnailView(
                    url: selectedScreenshot.url,
                    maxPixel: 1600,
                    contentMode: .fit
                )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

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
                        Text("⌘O Open in Finder")  // also make this a button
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
                    Button { beginRename() } label: {
                        Text("⌘N Rename").font(.caption).foregroundStyle(.secondary)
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
        let visibleScreenshots = filteredScreenshots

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
