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
      capture window  [--window-id N] [--app NAME] [--title TEXT]
      capture display [--display-id N]
      capture region  --x N --y N --width N --height N [--display-id N]

    Options for capture:
      --max-dimension N   downscale so the longest side is at most N pixels
      --inline            also return the image as base64
      --client NAME       name shown in Ollo's permission prompt

    Region values are points, relative to the display, from its top-left corner.
    Set OLLO_SOCKET to use a different socket path.
    """

// MARK: - Output

func printJSON(_ object: [String: Any]) {
    let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    print(String(decoding: data, as: UTF8.self))
}

func fail(_ code: String, _ message: String, hint: String) -> Never {
    printJSON(["ok": false, "error": ["code": code, "message": message, "hint": hint]])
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
case "list-displays", "list-windows":
    request["command"] = command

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

// MARK: - Socket

let socketPath =
    ProcessInfo.processInfo.environment["OLLO_SOCKET"]
    ?? NSHomeDirectory() + "/Library/Application Support/Ollo/ollo.sock"

let notRunning = {
    fail("ollo_not_running", "Ollo is not running.", hint: "Start Ollo, then retry.")
}

var address = sockaddr_un()
address.sun_family = sa_family_t(AF_UNIX)
address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)

let pathBytes = socketPath.utf8CString.map { UInt8(bitPattern: $0) }

guard pathBytes.count <= MemoryLayout.size(ofValue: address.sun_path) else {
    fail("invalid_request", "The socket path is too long.", hint: "Use a shorter OLLO_SOCKET path.")
}

withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: pathBytes) }

let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
guard descriptor >= 0 else { notRunning() }

let connected = withUnsafePointer(to: &address) { pointer in
    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
    }
}

guard connected == 0 else { notRunning() }

// Waiting for the user's answer to a permission prompt can take a while.
var timeout = timeval(tv_sec: 120, tv_usec: 0)
setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

var noSigPipe: Int32 = 1
setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

var payload = (try? JSONSerialization.data(withJSONObject: request, options: [.sortedKeys])) ?? Data()
payload.append(0x0A)

let sent = payload.withUnsafeBytes { raw -> Bool in
    var offset = 0

    while offset < raw.count {
        let written = write(descriptor, raw.baseAddress! + offset, raw.count - offset)
        if written <= 0 { return false }
        offset += written
    }

    return true
}

guard sent else { notRunning() }

var response = Data()
var chunk = [UInt8](repeating: 0, count: 65536)

while true {
    let count = read(descriptor, &chunk, chunk.count)
    if count <= 0 { break }
    response.append(contentsOf: chunk[..<count])
}

close(descriptor)

guard
    let object = try? JSONSerialization.jsonObject(with: response) as? [String: Any],
    let ok = object["ok"] as? Bool
else {
    fail(
        "internal_error",
        "Ollo did not return a valid response.",
        hint: "Check Ollo's log, then retry."
    )
}

print(String(decoding: response, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
exit(ok ? 0 : 1)
