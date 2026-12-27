// Sources/Ollo/Views/Components/WindowPickerView.swift
import AppKit
import SwiftUI

struct WindowPickerView: View {
    let onCaptured: (URL) -> Void
    let onCancel: () -> Void
    let onError: (String) -> Void

    @State private var windows: [WindowCaptureOption] = []
    @State private var thumbnails: [CGWindowID: CGImage] = [:]
    @State private var selectedWindowID: CGWindowID?
    @State private var isLoading = true
    @State private var isCapturing = false
    @State private var errorMessage: String?

    private var config: WindowPickerSettings {
        AppConfig.shared.windowPicker
    }

    private var selectedWindow: WindowCaptureOption? {
        windows.first { $0.id == selectedWindowID }
    }

    var body: some View {
        VStack(spacing: 10) {
            header

            Divider()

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
            Text(config.title)
                .font(.title2.bold())

            Text(config.description)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var windowList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(windows) { option in
                        windowRow(option)
                            .id(option.id)
                    }
                }
                .padding(.vertical, 4)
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
            HStack(spacing: 14) {
                Group {
                    if let image = thumbnails[option.id] {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(.white.opacity(0.06))

                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }
                .frame(width: 144, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 6) {
                    Text(option.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Text(option.applicationName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if !option.isOnCurrentDesktop {
                        Text(config.otherDesktopBadge)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                .white.opacity(0.08),
                                in: Capsule()
                            )
                    }
                }

                Spacer(minLength: 4)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color(red: 0.27, green: 0.26, blue: 0.37))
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

            Text(config.selectionHint)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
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

    private func moveSelection(_ offset: Int) {
        guard !windows.isEmpty, !isCapturing else { return }

        let currentIndex =
            windows.firstIndex {
                $0.id == selectedWindowID
            } ?? 0

        let nextIndex = min(
            max(currentIndex + offset, 0),
            windows.count - 1
        )

        selectedWindowID = windows[nextIndex].id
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
