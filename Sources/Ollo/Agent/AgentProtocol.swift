// Sources/Ollo/Agent/AgentProtocol.swift
import Foundation

/// JSON conventions shared by the app, the CLI and the MCP wrapper.
enum AgentJSON {
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}

// MARK: - Request

struct AgentRequest: Codable, Equatable, Sendable {
    enum Command: String, Codable, Sendable {
        case listDisplays = "list-displays"
        case listWindows = "list-windows"
        case capture
        /// The screenshot the user sent with "Send to AI".
        case shared
    }

    struct Target: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable {
            case window
            case display
            case region
        }

        var kind: Kind

        // window
        var windowId: UInt32?
        var app: String?
        var title: String?

        // display and region. Omitted means the main display.
        var displayId: UInt32?

        // region: points, relative to the display, top-left origin.
        var x: Double?
        var y: Double?
        var width: Double?
        var height: Double?
    }

    var command: Command
    var target: Target?
    /// Name the client reports for itself, shown in the consent prompt.
    var clientName: String?
    /// Downscale so the longest side is at most this many pixels.
    var maxDimension: Int?
    /// Also return the image as base64 in the response.
    var inline: Bool?

    /// Returns the first problem with the request, or nil if it is well formed.
    func validate() -> AgentError? {
        if let maxDimension, maxDimension < 16 {
            return AgentError(.invalidRequest, "max_dimension must be at least 16.")
        }

        guard command == .capture else { return nil }

        guard let target else {
            return AgentError(.invalidRequest, "capture needs a target.")
        }

        switch target.kind {
        case .window:
            let hasApp = !(target.app ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            let hasTitle = !(target.title ?? "").trimmingCharacters(in: .whitespaces).isEmpty

            guard target.windowId != nil || hasApp || hasTitle else {
                return AgentError(
                    .invalidRequest,
                    "A window target needs window_id, app or title."
                )
            }

        case .display:
            break

        case .region:
            guard
                let x = target.x, let y = target.y,
                let width = target.width, let height = target.height
            else {
                return AgentError(
                    .invalidRequest,
                    "A region target needs x, y, width and height."
                )
            }

            guard x.isFinite, y.isFinite, width.isFinite, height.isFinite else {
                return AgentError(.invalidRegion, "Region values must be finite numbers.")
            }

            guard width > 0, height > 0, x >= 0, y >= 0 else {
                return AgentError(
                    .invalidRegion,
                    "Region needs a positive width and height and a non-negative origin."
                )
            }
        }

        return nil
    }
}

// MARK: - Response

struct AgentFrame: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}

struct DisplayInfo: Codable, Equatable, Sendable {
    var id: UInt32
    var isMain: Bool
    var isBuiltIn: Bool
    /// Size in points.
    var width: Int
    var height: Int
    /// Pixels per point.
    var scale: Double
}

struct WindowInfo: Codable, Equatable, Sendable {
    var id: UInt32
    var app: String
    var bundleId: String?
    var title: String
    /// False for windows on another desktop or minimized.
    var isOnScreen: Bool
    var frame: AgentFrame
}

struct CaptureResult: Codable, Equatable, Sendable {
    var path: String
    var width: Int
    var height: Int
    /// What was captured, for example the window's app and title.
    var description: String
    /// Present only when the request asked for `inline`.
    var imageBase64: String?
}

struct AgentResponse: Codable, Equatable, Sendable {
    var ok: Bool
    var displays: [DisplayInfo]?
    var windows: [WindowInfo]?
    var capture: CaptureResult?
    var error: AgentError?

    static func displays(_ value: [DisplayInfo]) -> AgentResponse {
        AgentResponse(ok: true, displays: value)
    }

    static func windows(_ value: [WindowInfo]) -> AgentResponse {
        AgentResponse(ok: true, windows: value)
    }

    static func capture(_ value: CaptureResult) -> AgentResponse {
        AgentResponse(ok: true, capture: value)
    }

    static func failure(_ error: AgentError) -> AgentResponse {
        AgentResponse(ok: false, error: error)
    }
}
