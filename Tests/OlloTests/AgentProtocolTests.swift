import Foundation
import Testing

@testable import Ollo

@Suite("Agent errors")
struct AgentErrorTests {
    @Test("Every failure code has a hint in app.json")
    func everyCodeHasAHint() {
        for code in AgentErrorCode.allCases {
            let hint = code.hint
            #expect(hint != nil && !(hint ?? "").isEmpty, "missing hint for \(code.rawValue)")
        }
    }

    @Test("Error codes use snake_case raw values")
    func rawValues() {
        for code in AgentErrorCode.allCases {
            #expect(code.rawValue == code.rawValue.lowercased())
            #expect(!code.rawValue.contains(" ") && !code.rawValue.contains("-"))
        }
    }

    @Test("Hints in config match real codes, with no stale entries")
    func noStaleHints() {
        let known = Set(AgentErrorCode.allCases.map(\.rawValue))
        let configured = Set(AppConfig.shared.agent.hints.keys)
        #expect(configured == known)
    }
}

@Suite("Agent request validation")
struct AgentRequestTests {
    private func capture(_ target: AgentRequest.Target?) -> AgentRequest {
        AgentRequest(command: .capture, target: target)
    }

    @Test("List commands need no target")
    func listCommands() {
        #expect(AgentRequest(command: .listWindows).validate() == nil)
        #expect(AgentRequest(command: .listDisplays).validate() == nil)
    }

    @Test("Capture without a target is rejected")
    func captureNeedsTarget() {
        #expect(capture(nil).validate()?.code == .invalidRequest)
    }

    @Test("Window target needs an ID, app or title")
    func windowTarget() {
        #expect(capture(.init(kind: .window)).validate()?.code == .invalidRequest)
        #expect(capture(.init(kind: .window, app: "  ")).validate()?.code == .invalidRequest)
        #expect(capture(.init(kind: .window, windowId: 42)).validate() == nil)
        #expect(capture(.init(kind: .window, app: "Chrome")).validate() == nil)
        #expect(capture(.init(kind: .window, title: "GitHub")).validate() == nil)
    }

    @Test("Display target works with or without an ID")
    func displayTarget() {
        #expect(capture(.init(kind: .display)).validate() == nil)
        #expect(capture(.init(kind: .display, displayId: 1)).validate() == nil)
    }

    @Test("Region target needs all four numbers")
    func regionNeedsNumbers() {
        #expect(capture(.init(kind: .region)).validate()?.code == .invalidRequest)
        #expect(
            capture(.init(kind: .region, x: 0, y: 0, width: 100)).validate()?.code == .invalidRequest
        )
    }

    @Test("Region must be positive and inside the plane")
    func regionValues() {
        func region(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> AgentRequest {
            capture(.init(kind: .region, x: x, y: y, width: w, height: h))
        }

        #expect(region(10, 10, 100, 50).validate() == nil)
        #expect(region(10, 10, 0, 50).validate()?.code == .invalidRegion)
        #expect(region(10, 10, 100, -5).validate()?.code == .invalidRegion)
        #expect(region(-1, 10, 100, 50).validate()?.code == .invalidRegion)
        #expect(region(.nan, 10, 100, 50).validate()?.code == .invalidRegion)
        #expect(region(10, 10, .infinity, 50).validate()?.code == .invalidRegion)
    }

    @Test("max_dimension must be sensible")
    func maxDimension() {
        var request = AgentRequest(command: .listWindows)
        request.maxDimension = 8
        #expect(request.validate()?.code == .invalidRequest)

        request.maxDimension = 1024
        #expect(request.validate() == nil)
    }
}

@Suite("Agent JSON")
struct AgentJSONTests {
    @Test("A request decodes from the snake_case JSON a client sends")
    func decodesClientJSON() throws {
        let json = """
            {"command":"capture","client_name":"claude-code","max_dimension":1600,
             "target":{"kind":"window","window_id":42,"app":"Google Chrome"}}
            """

        let request = try AgentJSON.makeDecoder().decode(AgentRequest.self, from: Data(json.utf8))

        #expect(request.command == .capture)
        #expect(request.clientName == "claude-code")
        #expect(request.maxDimension == 1600)
        #expect(request.target?.kind == .window)
        #expect(request.target?.windowId == 42)
        #expect(request.target?.app == "Google Chrome")
    }

    @Test("Command names use dashes, as typed on the command line")
    func commandNames() throws {
        let json = #"{"command":"list-windows"}"#
        let request = try AgentJSON.makeDecoder().decode(AgentRequest.self, from: Data(json.utf8))
        #expect(request.command == .listWindows)
    }

    @Test("An unknown command fails to decode")
    func unknownCommand() {
        let json = #"{"command":"format-disk"}"#
        #expect(throws: (any Error).self) {
            try AgentJSON.makeDecoder().decode(AgentRequest.self, from: Data(json.utf8))
        }
    }

    @Test("A failure response carries code, message and hint")
    func failureShape() throws {
        let response = AgentResponse.failure(AgentError(.notFound, "No window titled X."))
        let data = try AgentJSON.makeEncoder().encode(response)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let error = try #require(object["error"] as? [String: Any])

        #expect(object["ok"] as? Bool == false)
        #expect(error["code"] as? String == "not_found")
        #expect(error["message"] as? String == "No window titled X.")
        #expect((error["hint"] as? String)?.isEmpty == false)
        #expect(object["capture"] == nil)
    }

    @Test("A capture response round-trips")
    func captureRoundTrip() throws {
        let original = AgentResponse.capture(
            CaptureResult(path: "/tmp/a.png", width: 3420, height: 2224, description: "Chrome")
        )

        let data = try AgentJSON.makeEncoder().encode(original)
        let decoded = try AgentJSON.makeDecoder().decode(AgentResponse.self, from: data)

        #expect(decoded == original)
        #expect(String(decoding: data, as: UTF8.self).contains("\"image_base64\"") == false)
    }

    @Test("Window info uses snake_case keys")
    func windowKeys() throws {
        let window = WindowInfo(
            id: 7, app: "Xcode", bundleId: "com.apple.dt.Xcode", title: "Ollo",
            isOnScreen: false, frame: AgentFrame(x: 0, y: 0, width: 100, height: 50)
        )
        let text = String(
            decoding: try AgentJSON.makeEncoder().encode(AgentResponse.windows([window])),
            as: UTF8.self
        )

        #expect(text.contains("\"bundle_id\""))
        #expect(text.contains("\"is_on_screen\":false"))
    }
}
