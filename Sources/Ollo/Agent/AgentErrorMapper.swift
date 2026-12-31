// Sources/Ollo/Agent/AgentErrorMapper.swift
import Foundation

enum AgentErrorMapper {
    static let screenCaptureKitDomain = "com.apple.ScreenCaptureKit.SCStreamErrorDomain"
    /// SCStreamError.userDeclined: Screen Recording permission is missing.
    static let userDeclinedCode = -3801

    static func map(_ error: Error) -> AgentError {
        if let agentError = error as? AgentError {
            return agentError
        }

        if let captureError = error as? ScreenshotService.CaptureError {
            switch captureError {
            case .noLastRegion:
                return AgentError(.invalidRequest, captureError.localizedDescription)
            case .noDisplay:
                return AgentError(.notFound, captureError.localizedDescription)
            case .invalidRegion:
                return AgentError(.invalidRegion, captureError.localizedDescription)
            case .saveFailed:
                return AgentError(.captureFailed, captureError.localizedDescription)
            }
        }

        let nsError = error as NSError

        if nsError.domain == screenCaptureKitDomain, nsError.code == userDeclinedCode {
            return AgentError(
                .screenRecordingDenied,
                "Screen Recording permission has not been granted."
            )
        }

        return AgentError(
            .captureFailed,
            "\(nsError.localizedDescription) (\(nsError.domain) \(nsError.code))"
        )
    }
}
