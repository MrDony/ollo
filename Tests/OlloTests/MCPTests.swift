import Foundation
import Testing

@testable import Ollo

private final class BundleToken {}

private func mcpExecutable() throws -> URL {
    let products = Bundle(for: BundleToken.self).bundleURL.deletingLastPathComponent()
    let url = products.appendingPathComponent("ollo-cli")
    try #require(FileManager.default.isExecutableFile(atPath: url.path), "ollo-cli was not built")
    return url
}

/// Runs `ollo-cli mcp`, sends `lines`, closes stdin and returns every reply line as JSON.
private func runMCP(_ lines: [String], socket: String) async throws -> [[String: Any]] {
    let result = try await runProcess(
        try mcpExecutable(),
        arguments: ["mcp"],
        environment: ["OLLO_SOCKET": socket, "HOME": NSHomeDirectory(), "OLLO_NO_AUTOLAUNCH": "1"],
        input: Data((lines.joined(separator: "\n") + "\n").utf8)
    )

    try #require(!result.timedOut, "ollo-cli mcp did not exit after stdin closed")

    return result.text
        .split(separator: "\n")
        .compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
}

private func shortSocketPath() -> String {
    "/tmp/ollo-m-\(UUID().uuidString.prefix(8)).sock"
}

private let initialize =
    #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","clientInfo":{"name":"claude-code","version":"1"},"capabilities":{}}}"#

private func call(_ id: Int, _ tool: String, _ arguments: String = "{}") -> String {
    #"{"jsonrpc":"2.0","id":\#(id),"method":"tools/call","params":{"name":"\#(tool)","arguments":\#(arguments)}}"#
}

private func reply(_ replies: [[String: Any]], id: Int) -> [String: Any]? {
    replies.first { $0["id"] as? Int == id }
}

private func result(_ replies: [[String: Any]], id: Int) -> [String: Any]? {
    reply(replies, id: id)?["result"] as? [String: Any]
}

extension Subprocess {
@Suite("MCP server (ollo-cli mcp)")
struct MCPTests {
    private let backend = FakeBackend()
    private let consent = FakeConsent()

    private func startServer() throws -> (AgentServer, String) {
        backend.windowList = [
            TestWindows.window(1, "Google Chrome", "GitHub"),
            TestWindows.window(3, "Xcode", "Ollo", onScreen: false),
        ]

        let service = makeService(backend: backend, consent: consent)
        let path = shortSocketPath()
        let server = AgentServer(path: path) { data, peer in
            await service.process(data, peer: peer)
        }
        try server.start()
        return (server, path)
    }

    private func texts(_ result: [String: Any]?) -> [String] {
        (result?["content"] as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
    }

    private func images(_ result: [String: Any]?) -> [[String: Any]] {
        (result?["content"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "image" }
    }

    @Test("initialize negotiates the protocol version and advertises tools")
    func handshake() async throws {
        let replies = try await runMCP([initialize], socket: shortSocketPath())
        let result = try #require(result(replies, id: 1))
        let info = try #require(result["serverInfo"] as? [String: Any])

        #expect(result["protocolVersion"] as? String == "2025-06-18")
        #expect(info["name"] as? String == "ollo")
        #expect((result["capabilities"] as? [String: Any])?["tools"] != nil)
        #expect((result["instructions"] as? String)?.isEmpty == false)
    }

    @Test("An unknown protocol version falls back to one the server supports")
    func versionFallback() async throws {
        let line =
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"1999-01-01"}}"#
        let replies = try await runMCP([line], socket: shortSocketPath())

        #expect(result(replies, id: 1)?["protocolVersion"] as? String == "2025-06-18")
    }

    @Test("tools/list describes the six tools with object schemas")
    func toolList() async throws {
        let replies = try await runMCP(
            [initialize, #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#],
            socket: shortSocketPath()
        )
        let tools = try #require(result(replies, id: 2)?["tools"] as? [[String: Any]])

        #expect(
            Set(tools.compactMap { $0["name"] as? String })
                == ["list_windows", "list_displays", "capture_window", "capture_display", "capture_region",
                    "get_shared_screenshot"]
        )

        for tool in tools {
            #expect((tool["description"] as? String)?.isEmpty == false)
            #expect((tool["inputSchema"] as? [String: Any])?["type"] as? String == "object")
        }

        let region = try #require(tools.first { $0["name"] as? String == "capture_region" })
        let required = (region["inputSchema"] as? [String: Any])?["required"] as? [String]
        #expect(Set(required ?? []) == ["x", "y", "width", "height"])
    }

    @Test("Notifications get no reply, ping is answered, unknown methods are errors")
    func protocolBasics() async throws {
        let replies = try await runMCP(
            [
                initialize,
                #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
                #"{"jsonrpc":"2.0","id":2,"method":"ping"}"#,
                #"{"jsonrpc":"2.0","id":3,"method":"resources/list"}"#,
            ],
            socket: shortSocketPath()
        )

        #expect(replies.count == 3)
        #expect(result(replies, id: 2) != nil)
        #expect((reply(replies, id: 3)?["error"] as? [String: Any])?["code"] as? Int == -32601)
    }

    @Test("A malformed line gets a parse error and later requests still work")
    func parseError() async throws {
        let replies = try await runMCP(
            ["{not json", #"{"jsonrpc":"2.0","id":5,"method":"ping"}"#],
            socket: shortSocketPath()
        )

        let parseError = replies.first { ($0["error"] as? [String: Any])?["code"] as? Int == -32700 }
        #expect(parseError != nil)
        #expect(result(replies, id: 5) != nil)
    }

    @Test("list_windows returns the windows as text")
    func listWindows() async throws {
        let (server, socket) = try startServer()
        defer { server.stop() }

        let replies = try await runMCP([initialize, call(2, "list_windows")], socket: socket)
        let result = try #require(result(replies, id: 2))
        let text = try #require(texts(result).first)

        #expect(result["isError"] as? Bool == false)
        #expect(text.contains("\"Xcode\"") && text.contains("\"is_on_screen\":false"))
    }

    @Test("capture_window returns details as text and the image itself")
    func captureWindow() async throws {
        let (server, socket) = try startServer()
        defer { server.stop(); backend.cleanUp() }

        let replies = try await runMCP(
            [initialize, call(2, "capture_window", #"{"app":"xcode"}"#)],
            socket: socket
        )
        let result = try #require(result(replies, id: 2))
        let text = try #require(texts(result).first)
        let image = try #require(images(result).first)
        let data = try #require(Data(base64Encoded: image["data"] as? String ?? ""))

        #expect(result["isError"] as? Bool == false)
        #expect(image["mimeType"] as? String == "image/png")
        #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(text.contains("\"path\""))
        #expect(!text.contains("image_base64"), "the image must not be duplicated in the text")
    }

    @Test("A JPEG capture is labelled as JPEG")
    func jpegCaptureIsLabelled() async throws {
        let (server, socket) = try startServer()
        defer { server.stop(); backend.cleanUp() }
        backend.format = .jpeg

        let replies = try await runMCP([initialize, call(2, "capture_display")], socket: socket)
        let image = try #require(images(result(replies, id: 2)).first)
        let data = try #require(Data(base64Encoded: image["data"] as? String ?? ""))

        #expect(data.starts(with: [0xFF, 0xD8, 0xFF]))
        #expect(image["mimeType"] as? String == "image/jpeg")
    }

    @Test("Captures are downsized for the model by default, and the caller can override")
    func defaultMaxDimension() async throws {
        let (server, socket) = try startServer()
        defer { server.stop(); backend.cleanUp() }
        backend.image = TestImages.content(width: 3000, height: 1500)

        let replies = try await runMCP(
            [
                initialize,
                call(2, "capture_display"),
                call(3, "capture_display", #"{"max_dimension":400}"#),
            ],
            socket: socket
        )

        func width(_ id: Int) throws -> Int {
            let text = try #require(texts(result(replies, id: id)).first)
            let object = try #require(
                try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
            )
            return try #require((object["capture"] as? [String: Any])?["width"] as? Int)
        }

        #expect(try width(2) == MCPServerDefaults.maxDimension)
        #expect(try width(3) == 400)
    }

    @Test("The client's name from initialize is passed on for the permission prompt")
    func clientName() async throws {
        let (server, socket) = try startServer()
        defer { server.stop() }

        _ = try await runMCP([initialize, call(2, "list_displays")], socket: socket)

        #expect(consent.reportedNames.all == ["claude-code"])
    }

    @Test("A refused request is flagged as an error and keeps the hint")
    func refused() async throws {
        let (server, socket) = try startServer()
        defer { server.stop() }
        consent.outcome = .denied

        let replies = try await runMCP([initialize, call(2, "list_windows")], socket: socket)
        let result = try #require(result(replies, id: 2))
        let text = try #require(texts(result).first)

        #expect(result["isError"] as? Bool == true)
        #expect(text.contains("consent_denied"))
        #expect(text.contains("\"hint\""))
    }

    @Test("An ambiguous window is an error that lists the candidates")
    func ambiguous() async throws {
        let (server, socket) = try startServer()
        defer { server.stop() }
        backend.windowList.append(TestWindows.window(9, "Google Chrome", "Claude"))

        let replies = try await runMCP(
            [initialize, call(2, "capture_window", #"{"app":"chrome"}"#)],
            socket: socket
        )
        let result = try #require(result(replies, id: 2))
        let text = try #require(texts(result).first)

        #expect(result["isError"] as? Bool == true)
        #expect(text.contains("ambiguous_target") && text.contains("9"))
    }

    @Test("When Ollo is not running the tool result says so")
    func notRunning() async throws {
        let replies = try await runMCP(
            [initialize, call(2, "list_windows")],
            socket: shortSocketPath()
        )
        let result = try #require(result(replies, id: 2))

        #expect(result["isError"] as? Bool == true)
        #expect(texts(result).first?.contains("ollo_not_running") == true)
    }

    @Test("An unknown tool is a protocol error, not a tool result")
    func unknownTool() async throws {
        let replies = try await runMCP([initialize, call(2, "format_disk")], socket: shortSocketPath())

        #expect((reply(replies, id: 2)?["error"] as? [String: Any])?["code"] as? Int == -32602)
    }
}
}

/// Mirrors MCPServer.defaultMaxDimension in the CLI target, which tests cannot import.
private enum MCPServerDefaults {
    static let maxDimension = 1568
}
