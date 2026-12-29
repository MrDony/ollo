// Sources/Ollo/Views/Components/WindowPickerView.swift
import AppKit
import SwiftUI

struct WindowPickerView: View {
    let onCaptured: (URL) -> Void
    let onCancel: () -> Void
    let onError: (String) -> Void

    @State private var windows: [WindowCaptureOption] = []
    @State private var thumbnails: [CGWindowID: CGImage] = [:]
    /// Windows macOS gave no preview of; they can still be tried.
    @State private var withoutPreview: Set<CGWindowID> = []
    @State private var selectedWindowID: CGWindowID?
    @State private var isLoading = true
    @State private var isCapturing = false
    @State private var errorMessage: String?

    private let columns = 3

    private var config: WindowPickerSettings {
        AppConfig.shared.windowPicker
    }

    private var selectedWindow: WindowCaptureOption? {
        windows.first { $0.id == selectedWindowID }
    }

    @Environment(\.railFocused) private var railFocused

    var body: some View {
        VStack(spacing: 12) {
            header

            Group {
                if isLoading {
                    ProgressView(config.loadingMessage)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    ContentUnavailableView(
                        config.loadFailureMessage,
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorMessage)
                    )
                } else if windows.isEmpty {
                    ContentUnavailableView(
                        config.emptyMessage,
                        systemImage: "macwindow"
                    )
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.84)) {
                        windowList
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            footer
        }
        .task {
            await loadWindows()
            // sleep(1) // slight delay to ensure the view is fully rendered before capturing
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloCaptureSelectedWindow)
        ) { _ in
            guard !isLoading,
                !isCapturing,
                let selectedWindow
            else {
                return
            }

            capture(selectedWindow)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloNavigateSelection)
        ) { notification in
            guard let direction = notification.object as? String else {
                return
            }

            guard !railFocused,
                let step = GridStep.Direction(named: direction, controls: AppConfig.shared.controls)
            else { return }

            moveSelection(step)
        }

    }

    private var header: some View {
        ScreenTitle(
            title: config.title,
            detail: isLoading ? nil : "\(windows.count) window\(windows.count == 1 ? "" : "s")")
    }

    private var windowList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: 12), count: columns),
                    spacing: 12
                ) {
                    ForEach(windows) { option in
                        windowRow(option)
                            .id(option.id)
                    }
                }
                .padding(2)
            }
            .scrollIndicators(ScrollIndicatorVisibility.hidden)
            .onChange(of: selectedWindowID) { _, newValue in
                guard let newValue else { return }

                withAnimation(.easeInOut(duration: 0.15)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    private func windowRow(_ option: WindowCaptureOption) -> some View {
        let isSelected = selectedWindowID == option.id

        return Button {
            selectedWindowID = option.id
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Theme.raised)

                    if let image = thumbnails[option.id] {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .padding(6)
                    } else if withoutPreview.contains(option.id) {
                        Image(systemName: "macwindow")
                            .font(.system(size: 26))
                            .foregroundStyle(Theme.muted)
                    } else {
                            ProgressView()
                                .controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 128)

                Text(option.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)

                Text(
                    option.isOnCurrentDesktop
                        ? option.applicationName
                        : "\(option.applicationName) · \(config.otherDesktopBadge)"
                )
                .font(.system(size: 11))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SelectionBackground(isSelected: isSelected, radius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isCapturing)
    }

    private var footer: some View {
        VStack(spacing: 12) {
            if isCapturing {
                ProgressView()
                    .controlSize(.small)
            }

            KeyHints(text: config.selectionHint)
        }
    }

    @MainActor
    private func loadWindows() async {
        isLoading = true
        errorMessage = nil
        windows = []
        thumbnails = [:]
        selectedWindowID = nil

        do {
            windows = try await ScreenshotService.availableWindows()

            selectedWindowID = windows.first?.id

            // Show the list now; thumbnails fill in as they arrive.
            withAnimation(.spring(response: 0.35, dampingFraction: 0.84)) {
                isLoading = false
            }

            for option in windows {
                guard !Task.isCancelled else { return }

                do {
                    let image =
                        try await ScreenshotService
                        .captureWindowThumbnail(option)

                    thumbnails[option.id] = image
                } catch {
                    withoutPreview.insert(option.id)
                    print(
                        "Ollo (WindowPickerView.swift): Thumbnail failed for \(option.title): \(error)"
                    )
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        withAnimation(.spring(response: 0.35, dampingFraction: 0.84)) {
            isLoading = false
        }
    }

    private func moveSelection(_ direction: GridStep.Direction) {
        guard !isCapturing else { return }

        let current = windows.firstIndex { $0.id == selectedWindowID } ?? 0

        // Past the left column is the side bar.
        if direction == .left && current % columns == 0 {
            NotificationCenter.default.post(name: .olloFocusRail, object: nil)
            return
        }
        guard !windows.isEmpty else { return }
        let next = GridStep.index(
            from: current, moving: direction, columns: columns, count: windows.count)

        selectedWindowID = windows[next].id
    }

    @MainActor
    private func capture(_ option: WindowCaptureOption) {
        guard !isCapturing else { return }

        isCapturing = true

        Task {
            do {
                let url = try await ScreenshotService.captureWindow(option)
                isCapturing = false
                onCaptured(url)
            } catch {
                isCapturing = false
                onError(error.localizedDescription)
            }
        }
    }
}
