// /Sources/Ollo/Views/Components/DisplayPickerView.swift
import AppKit
import SwiftUI

struct DisplayPickerView: View {
    let onCaptured: (URL) -> Void
    let onCancel: () -> Void
    let onError: (String) -> Void

    @State private var displays: [DisplayCaptureOption] = []
    @State private var thumbnails: [CGDirectDisplayID: CGImage] = [:]
    @State private var selectedDisplayID: CGDirectDisplayID?
    @State private var isLoading = true
    @State private var isCapturing = false
    @State private var errorMessage: String?

    private let columns = 2

    private var selectedDisplay: DisplayCaptureOption? {
        displays.first { $0.id == selectedDisplayID }
    }

    @Environment(\.railFocused) private var railFocused

    var body: some View {
        VStack(spacing: 12) {
            header

            Group {
                if isLoading {
                    ProgressView("Finding available displays…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    ContentUnavailableView(
                        "Displays Could Not Load",
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorMessage)
                    )
                } else if displays.isEmpty {
                    ContentUnavailableView(
                        "No Other Displays Found",
                        systemImage: "display.2"
                    )
                } else {
                    displayList
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            footer
        }
        .task {
            await loadDisplays()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloCaptureSelectedDisplay)
        ) { _ in
            guard
                !isLoading,
                !isCapturing,
                let selectedDisplay
            else {
                return
            }

            capture(selectedDisplay)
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
        ScreenTitle(title: "Choose a display")
    }

    private var displayList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: 12), count: columns),
                    spacing: 12
                ) {
                    ForEach(displays) { option in
                        displayRow(option)
                            .id(option.id)
                    }
                }
                .padding(2)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selectedDisplayID) { _, newValue in
                guard let newValue else { return }

                withAnimation(.easeInOut(duration: 0.15)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    private func displayRow(_ option: DisplayCaptureOption) -> some View {
        let isSelected = selectedDisplayID == option.id

        return Button {
            selectedDisplayID = option.id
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
                    } else {
                            Image(systemName: "display")
                                .font(.system(size: 26))
                                .foregroundStyle(Theme.muted)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 160)

                Text(option.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)

                Text("\(option.detail) · \(option.resolution)")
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

            KeyHints(text: "↑↓←→ move   ↵ capture   esc back")
        }
    }

    @MainActor
    private func loadDisplays() async {
        isLoading = true
        errorMessage = nil
        displays = []
        thumbnails = [:]
        selectedDisplayID = nil

        do {
            displays = try await ScreenshotService.availableDisplays()
            selectedDisplayID = displays.first?.id

            // Show the list now; thumbnails fill in as they arrive.
            withAnimation(.spring(response: 0.35, dampingFraction: 0.84)) {
                isLoading = false
            }

            for option in displays {
                guard !Task.isCancelled else { return }

                do {
                    let image =
                        try await ScreenshotService
                        .captureDisplayThumbnail(option)

                    thumbnails[option.id] = image
                } catch {
                    print(
                        "Ollo (DisplayPickerView.swift): Thumbnail failed for \(option.name): \(error)"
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

        let current = displays.firstIndex { $0.id == selectedDisplayID } ?? 0

        // Past the left column is the side bar.
        if direction == .left && current % columns == 0 {
            NotificationCenter.default.post(name: .olloFocusRail, object: nil)
            return
        }
        guard !displays.isEmpty else { return }
        let next = GridStep.index(
            from: current, moving: direction, columns: columns, count: displays.count)

        selectedDisplayID = displays[next].id
    }

    @MainActor
    private func capture(_ option: DisplayCaptureOption) {
        guard !isCapturing else { return }

        isCapturing = true

        Task {
            do {
                let url = try await ScreenshotService.captureDisplay(option)
                isCapturing = false
                onCaptured(url)
            } catch {
                isCapturing = false
                onError(error.localizedDescription)
            }
        }
    }
}
