
import SwiftUI

struct WindowPickerView: View {
    let onCaptured: (URL) -> Void
    let onCancel: () -> Void

    @State private var windows: [WindowCaptureOption] = []
    @State private var isLoading = true
    @State private var isCapturing = false
    @State private var errorMessage: String?

    private var config: WindowPickerSettings {
        AppConfig.shared.windowPicker
    }

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text(config.title)
                    .font(.title2.bold())

                Text(config.description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)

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
                    List(windows) { option in
                        Button {
                            capture(option)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "macwindow")
                                    .font(.title2)
                                    .frame(width: 32)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(option.title)
                                        .font(.body.weight(.medium))
                                        .lineLimit(1)

                                    Text(option.applicationName)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Image(systemName: "arrow.down.to.line")
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isCapturing)
                    }
                }
            }
            .frame(minHeight: 220)

            if isCapturing {
                ProgressView()
                    .controlSize(.small)
            }

            HStack {
                Button(config.cancelButton, action: onCancel)
                    .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Refresh") {
                    Task {
                        await loadWindows()
                    }
                }
                .disabled(isLoading || isCapturing)
            }
        }
        .padding(20)
        .frame(width: 480, height: 480)
        .task {
            await loadWindows()
        }
        .alert(
            AppConfig.shared.capture.failureTitle,
            isPresented: Binding(
                get: { errorMessage != nil && !isLoading },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button(AppConfig.shared.ui.confirmationButton) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    @MainActor
    private func loadWindows() async {
        isLoading = true
        errorMessage = nil

        do {
            windows = try await ScreenshotService.availableWindows()
        } catch {
            windows = []
            errorMessage = error.localizedDescription
        }

        isLoading = false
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
                errorMessage = error.localizedDescription
            }
        }
    }
}
