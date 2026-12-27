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

    private var selectedDisplay: DisplayCaptureOption? {
        displays.first { $0.id == selectedDisplayID }
    }

    var body: some View {
        VStack(spacing: 10) {
            header

            Divider()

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

            switch direction {
            case AppConfig.shared.controls.directionDown:
                moveSelection(1)

            case AppConfig.shared.controls.directionUp:
                moveSelection(-1)

            default:
                break
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Choose a Display")
                .font(.title2.bold())

            Text("Select another connected display to capture.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var displayList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(displays) { option in
                        displayRow(option)
                            .id(option.id)
                    }
                }
                .padding(.vertical, 4)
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
            HStack(spacing: 14) {
                // Display thumbnail
                Group {
                    if let image = thumbnails[option.id] {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(.white.opacity(0.06))

                            Image(systemName: "display")
                                .font(.system(size: 26))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: 144, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 8))

                // Display information
                VStack(alignment: .leading, spacing: 6) {
                    Text(option.name)
                        .font(.system(size: 13, weight: .semibold))

                    Text(option.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    Text(option.resolution)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.65))
                }

                Spacer(minLength: 4)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(
                            Color(red: 0.27, green: 0.26, blue: 0.37)
                        )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected
                    ? Color(red: 0.17, green: 0.16, blue: 0.27)
                    : Color.white.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        isSelected
                            ? Color(
                                red: 0.52,
                                green: 0.47,
                                blue: 0.95
                            ).opacity(0.9)
                            : Color.white.opacity(0.07),
                        lineWidth: 1
                    )
            }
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

            Text("Use ↑ ↓ to select, Return to capture")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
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

    private func moveSelection(_ offset: Int) {
        guard !displays.isEmpty, !isCapturing else { return }

        let currentIndex =
            displays.firstIndex { $0.id == selectedDisplayID } ?? 0

        let nextIndex = min(
            max(currentIndex + offset, 0),
            displays.count - 1
        )

        selectedDisplayID = displays[nextIndex].id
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
