// Sources/OlloCLI/MCPServer.swift
import Darwin
import Foundation

/// `ollo-cli mcp`: a Model Context Protocol server over stdio.
///
/// An AI client such as Claude Code launches this process on the same Mac. Every tool
/// call is forwarded to the running Ollo app over its local socket, so Ollo's
/// permission prompt, denylist and toast apply exactly as for the plain CLI.
/// Nothing leaves the machine. stdout carries protocol messages only.
enum MCPServer {
    static let supportedVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]
    static let version = "0.1.0"

    /// Captures are resized for the model by default: full-resolution screenshots
    /// cost many tokens without adding detail the model can use.
    static let defaultMaxDimension = 1568

    static let instructions = """
        Ollo takes screenshots of this Mac. Call list_windows first, then capture a \
        window by its id. When the user says they sent or marked a screenshot, call \
        get_shared_screenshot. Windows on other desktops and minimized windows are listed and \
        can usually be captured. The user is asked to approve the first request, so a \
        failure with code consent_denied or consent_pending is a decision by the user, \
        not a fault. Every failure includes a hint.
        """

    private struct Session {
        var clientName: String?
    }

    static func run() -> Never {
        var session = Session()

        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            guard
                let object = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)),
                let message = object as? [String: Any]
            else {
                write(["jsonrpc": "2.0", "id": NSNull(), "error": error(-32700, "Parse error")])
                continue
            }

            handle(message, session: &session)
        }

        exit(0)
    }

    // MARK: - JSON-RPC

    private static func handle(_ message: [String: Any], session: inout Session) {
        // Responses to requests we never send, and notifications, need no reply.
        guard let method = message["method"] as? String, let id = message["id"] else { return }

        let params = message["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            let requested = params["protocolVersion"] as? String ?? ""
            let chosen = supportedVersions.contains(requested) ? requested : supportedVersions[0]

            if let info = params["clientInfo"] as? [String: Any] {
                session.clientName = info["name"] as? String
            }

            respond(
                id,
                result: [
                    "protocolVersion": chosen,
                    "capabilities": ["tools": [String: Any]()],
                    "serverInfo": ["name": "ollo", "version": version],
                    "instructions": instructions,
                ]
            )

        case "ping":
            respond(id, result: [String: Any]())

        case "tools/list":
            respond(id, result: ["tools": tools])

        case "tools/call":
            guard let name = params["name"] as? String else {
                write(["jsonrpc": "2.0", "id": id, "error": error(-32602, "Missing tool name")])
                return
            }

            let arguments = params["arguments"] as? [String: Any] ?? [:]

            guard let request = makeRequest(tool: name, arguments: arguments, client: session.clientName)
            else {
                write(["jsonrpc": "2.0", "id": id, "error": error(-32602, "Unknown tool \(name)")])
                return
            }

            respond(id, result: toolResult(OlloClient.send(request)))

        default:
            write(["jsonrpc": "2.0", "id": id, "error": error(-32601, "Method not found: \(method)")])
        }
    }

    private static func error(_ code: Int, _ message: String) -> [String: Any] {
        ["code": code, "message": message]
    }

    private static func respond(_ id: Any, result: [String: Any]) {
        write(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private static func write(_ object: [String: Any]) {
        print(OlloClient.serialize(object))
        fflush(stdout)
    }

    // MARK: - Tools

    private static func schema(
        _ properties: [String: [String: Any]],
        required: [String] = []
    ) -> [String: Any] {
        ["type": "object", "properties": properties, "required": required]
    }

    private static var maxDimensionProperty: [String: Any] {
        [
            "type": "integer",
            "description":
                "Longest side of the returned image in pixels. Defaults to \(defaultMaxDimension).",
        ]
    }

    static var tools: [[String: Any]] {
        [
            [
                "name": "get_shared_screenshot",
                "description":
                    "The screenshot the user chose to send you with \"Send to AI\" in Ollo, with their marks on it. Call this when the user refers to a screenshot they sent, shared or marked.",
                "inputSchema": schema(["max_dimension": maxDimensionProperty]),
            ],
            [
                "name": "list_windows",
                "description":
                    "List open windows with their ids, apps and titles, including windows on other desktops and minimized windows (is_on_screen is false for those).",
                "inputSchema": schema([:]),
            ],
            [
                "name": "list_displays",
                "description": "List the connected displays with their ids, sizes and scale.",
                "inputSchema": schema([:]),
            ],
            [
                "name": "capture_window",
                "description":
                    "Screenshot one window. Give window_id (from list_windows), or app and/or title to match by name. Several matches return an ambiguity error listing the candidates.",
                "inputSchema": schema([
                    "window_id": ["type": "integer", "description": "Id from list_windows."],
                    "app": ["type": "string", "description": "App name or bundle id, partial match."],
                    "title": ["type": "string", "description": "Window title, partial match."],
                    "max_dimension": maxDimensionProperty,
                ]),
            ],
            [
                "name": "capture_display",
                "description": "Screenshot a whole display. Defaults to the main display.",
                "inputSchema": schema([
                    "display_id": ["type": "integer", "description": "Id from list_displays."],
                    "max_dimension": maxDimensionProperty,
                ]),
            ],
            [
                "name": "capture_region",
                "description":
                    "Screenshot a rectangle of a display. x, y, width and height are points from the display's top-left corner.",
                "inputSchema": schema(
                    [
                        "x": ["type": "number"],
                        "y": ["type": "number"],
                        "width": ["type": "number"],
                        "height": ["type": "number"],
                        "display_id": ["type": "integer", "description": "Defaults to the main display."],
                        "max_dimension": maxDimensionProperty,
                    ],
                    required: ["x", "y", "width", "height"]
                ),
            ],
        ]
    }

    /// Maps a tool call to an Ollo request, or nil for an unknown tool.
    static func makeRequest(
        tool: String,
        arguments: [String: Any],
        client: String?
    ) -> [String: Any]? {
        var request: [String: Any]
        var target: [String: Any]?

        switch tool {
        case "get_shared_screenshot":
            request = [
                "command": "shared", "inline": true,
                "max_dimension": arguments["max_dimension"] ?? defaultMaxDimension,
            ]

        case "list_windows":
            request = ["command": "list-windows"]

        case "list_displays":
            request = ["command": "list-displays"]

        case "capture_window":
            request = ["command": "capture"]
            target = ["kind": "window"]
            copy(["window_id", "app", "title"], from: arguments, into: &target)

        case "capture_display":
            request = ["command": "capture"]
            target = ["kind": "display"]
            copy(["display_id"], from: arguments, into: &target)

        case "capture_region":
            request = ["command": "capture"]
            target = ["kind": "region"]
            copy(["x", "y", "width", "height", "display_id"], from: arguments, into: &target)

        default:
            return nil
        }

        if let target {
            request["target"] = target
            request["inline"] = true
            request["max_dimension"] = arguments["max_dimension"] ?? defaultMaxDimension
        }

        if let client { request["client_name"] = client }

        return request
    }

    private static func copy(
        _ keys: [String],
        from arguments: [String: Any],
        into target: inout [String: Any]?
    ) {
        for key in keys {
            if let value = arguments[key] { target?[key] = value }
        }
    }

    /// Captures follow the format chosen in Settings, so read it from the data itself.
    /// A JPEG starts with FF D8 FF, which is "/9j/" in base64.
    static func mimeType(ofBase64 data: String) -> String {
        data.hasPrefix("/9j/") ? "image/jpeg" : "image/png"
    }

    /// Success: the details as text, plus the image itself for captures.
    /// Failure: the error object, flagged so the model knows the call failed.
    static func toolResult(_ reply: OlloClient.Reply) -> [String: Any] {
        guard reply.ok else {
            return ["content": [["type": "text", "text": reply.text]], "isError": true]
        }

        var object = reply.object
        var content: [[String: Any]] = []
        var imageData: String?

        if var capture = object["capture"] as? [String: Any] {
            imageData = capture.removeValue(forKey: "image_base64") as? String
            object["capture"] = capture
        }

        content.append(["type": "text", "text": OlloClient.serialize(object)])

        if let imageData {
            content.append(["type": "image", "data": imageData, "mimeType": mimeType(ofBase64: imageData)])
        }

        return ["content": content, "isError": false]
    }
}
