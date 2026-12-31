// Sources/OlloCLI/main.swift
//
// ollo-cli: a thin client for the running Ollo app. It turns command line
// arguments into one JSON request, sends it over Ollo's local socket, and prints
// the one-line JSON response. It has no dependency on the app's code.
import Darwin
import Foundation

let usage = """
    ollo-cli: ask the running Ollo app for screenshots. Prints one line of JSON.

    Commands:
      list-displays
      list-windows
      shared          the screenshot you sent with "Send to AI"
      capture window  [--window-id N] [--app NAME] [--title TEXT]
      capture display [--display-id N]
      capture region  --x N --y N --width N --height N [--display-id N]
      mcp             run as an MCP server over stdio, for AI clients

    Options for capture:
      --max-dimension N   downscale so the longest side is at most N pixels
      --inline            also return the image as base64
      --client NAME       name shown in Ollo's permission prompt

    Region values are points, relative to the display, from its top-left corner.
    Set OLLO_SOCKET to use a different socket path.
    """

// MARK: - Output

func fail(_ code: String, _ message: String, hint: String) -> Never {
    print(OlloClient.failure(code, message, hint: hint).text)
    exit(1)
}

func invalid(_ message: String) -> Never {
    fail("invalid_request", message, hint: "Run ollo-cli --help for the commands and options.")
}

// MARK: - Arguments

let valueOptions: Set<String> = [
    "window-id", "app", "title", "display-id", "x", "y", "width", "height",
    "max-dimension", "client",
]
let flagOptions: Set<String> = ["inline"]

var arguments = Array(CommandLine.arguments.dropFirst())

guard let command = arguments.first else {
    print(usage)
    exit(2)
}

if ["--help", "-h", "help"].contains(command) {
    print(usage)
    exit(0)
}

if command == "mcp" {
    MCPServer.run()
}

arguments.removeFirst()

var values: [String: String] = [:]
var flags: Set<String> = []
var positional: [String] = []
var index = 0

while index < arguments.count {
    let argument = arguments[index]

    if argument.hasPrefix("--") {
        let name = String(argument.dropFirst(2))

        if flagOptions.contains(name) {
            flags.insert(name)
        } else if valueOptions.contains(name) {
            guard index + 1 < arguments.count else { invalid("--\(name) needs a value.") }
            values[name] = arguments[index + 1]
            index += 1
        } else {
            invalid("Unknown option --\(name).")
        }
    } else {
        positional.append(argument)
    }

    index += 1
}

@MainActor func unsigned(_ name: String) -> UInt32? {
    guard let text = values[name] else { return nil }
    guard let number = UInt32(text) else { invalid("--\(name) must be a whole number.") }
    return number
}

@MainActor func number(_ name: String) -> Double? {
    guard let text = values[name] else { return nil }
    guard let value = Double(text), value.isFinite else { invalid("--\(name) must be a number.") }
    return value
}

// MARK: - Request

var request: [String: Any] = [:]

switch command {
case "list-displays", "list-windows", "shared":
    request["command"] = command
    if command == "shared" {
        if flags.contains("inline") { request["inline"] = true }
        if let maxDimension = unsigned("max-dimension") { request["max_dimension"] = maxDimension }
    }

case "capture":
    guard let kind = positional.first, ["window", "display", "region"].contains(kind) else {
        invalid("capture needs a target: window, display or region.")
    }

    var target: [String: Any] = ["kind": kind]

    if let id = unsigned("window-id") { target["window_id"] = id }
    if let app = values["app"] { target["app"] = app }
    if let title = values["title"] { target["title"] = title }
    if let id = unsigned("display-id") { target["display_id"] = id }
    if let x = number("x") { target["x"] = x }
    if let y = number("y") { target["y"] = y }
    if let width = number("width") { target["width"] = width }
    if let height = number("height") { target["height"] = height }

    request["command"] = "capture"
    request["target"] = target

    if let maxDimension = unsigned("max-dimension") { request["max_dimension"] = maxDimension }
    if flags.contains("inline") { request["inline"] = true }

default:
    invalid("Unknown command \(command).")
}

if let client = values["client"] { request["client_name"] = client }

// MARK: - Send

let reply = OlloClient.send(request)

print(reply.text)
exit(reply.ok ? 0 : 1)
