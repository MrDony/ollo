// Sources/Ollo/Services/CaptureFeedback.swift
import Foundation

/// What happens after a capture was saved: copy it if Copy Mode is on, then tell the user.
/// Shared by the launcher and by the global shortcut, which works with the launcher closed.
@MainActor
enum CaptureFeedback {
    static func report(savedAt url: URL, copyMode: Bool) {
        let config = AppConfig.shared

        guard copyMode else {
            GeneralUtils.generateToast(
                title: config.capture.successTitle,
                message: config.capture.successMessage,
                thumbnailUrl: url,
                type: GeneralUtils.SUCCESS_TOAST_TYPE
            )
            return
        }

        do {
            try ClipboardService.copyImage(at: url)

            GeneralUtils.generateToast(
                title: config.capture.successTitle,
                message: config.copyMode.copiedMessage,
                thumbnailUrl: url,
                type: GeneralUtils.SUCCESS_TOAST_TYPE
            )
        } catch {
            GeneralUtils.generateToast(
                title: config.capture.successTitle,
                message: config.copyMode.copyFailureMessage,
                thumbnailUrl: url,
                type: GeneralUtils.ERROR_TOAST_TYPE
            )
        }
    }

    static func reportFailure(_ error: Error) {
        GeneralUtils.generateToast(
            title: AppConfig.shared.capture.failureTitle,
            message: error.localizedDescription,
            thumbnailUrl: nil,
            type: GeneralUtils.ERROR_TOAST_TYPE
        )
    }
}
