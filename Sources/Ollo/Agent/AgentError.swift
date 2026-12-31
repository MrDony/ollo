// Sources/Ollo/Agent/AgentError.swift
import Foundation

/// Why a request from an AI client failed. The raw value is what the client sees.
enum AgentErrorCode: String, Codable, CaseIterable, Sendable {
    case invalidRequest = "invalid_request"
    case notFound = "not_found"
    case ambiguousTarget = "ambiguous_target"
    case targetBlocked = "target_blocked"
    case invalidRegion = "invalid_region"
    case screenRecordingDenied = "screen_recording_denied"
    case consentDenied = "consent_denied"
    case consentPending = "consent_pending"
    case blankCapture = "blank_capture"
    case captureFailed = "capture_failed"
    case nothingShared = "nothing_shared"
    case olloNotRunning = "ollo_not_running"
    case internalError = "internal_error"

    /// Advice for the client, from `app.json` (`agent.hints`).
    var hint: String? {
        AppConfig.shared.agent.hints[rawValue]
    }
}

struct AgentError: Error, Codable, Equatable, Sendable {
    let code: AgentErrorCode
    let message: String
    let hint: String?

    init(_ code: AgentErrorCode, _ message: String) {
        self.code = code
        self.message = message
        self.hint = code.hint
    }
}
