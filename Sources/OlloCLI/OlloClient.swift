// Sources/OlloCLI/OlloClient.swift
import Darwin
import Foundation

/// Sends one request to the running Ollo app and returns its one-line reply.
/// If the app is not running, it is started first when an Ollo.app can be found.
enum OlloClient {
    struct Reply {
        let object: [String: Any]
        let text: String

        var ok: Bool { object["ok"] as? Bool == true }
    }

    static var socketPath: String {
        ProcessInfo.processInfo.environment["OLLO_SOCKET"]
            ?? NSHomeDirectory() + "/Library/Application Support/Ollo/ollo.sock"
    }

    static func serialize(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    static func failure(_ code: String, _ message: String, hint: String) -> Reply {
        let object: [String: Any] = [
            "ok": false,
            "error": ["code": code, "message": message, "hint": hint],
        ]

        return Reply(object: object, text: serialize(object))
    }

    private static var notRunning: Reply {
        failure("ollo_not_running", "Ollo is not running.", hint: "Start Ollo, then retry.")
    }

    // MARK: - Starting the app

    /// The Ollo app to start when it is not running: `OLLO_APP`, the app this tool lives
    /// in, or Ollo.app in ~/Applications or /Applications.
    static func appURL() -> URL? {
        let fileManager = FileManager.default
        var candidates: [URL] = []

        if let override = ProcessInfo.processInfo.environment["OLLO_APP"] {
            candidates.append(URL(fileURLWithPath: override))
        }

        var directory = Bundle.main.executableURL?.resolvingSymlinksInPath()

        while let current = directory, current.path != "/" {
            if current.pathExtension == "app" {
                candidates.append(current)
                break
            }

            directory = current.deletingLastPathComponent()
        }

        candidates.append(URL(fileURLWithPath: NSHomeDirectory() + "/Applications/Ollo.app"))
        candidates.append(URL(fileURLWithPath: "/Applications/Ollo.app"))

        return candidates.first { fileManager.fileExists(atPath: $0.path) }
    }

    private static var autoLaunchEnabled: Bool {
        ProcessInfo.processInfo.environment["OLLO_NO_AUTOLAUNCH"] != "1"
    }

    /// Starts the app and waits for its socket. Returns the connected descriptor.
    private static func launchAndConnect() -> Int32? {
        guard autoLaunchEnabled, let app = appURL() else { return nil }

        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        opener.arguments = ["-g", app.path]

        guard (try? opener.run()) != nil else { return nil }
        opener.waitUntilExit()

        // The app needs a moment to start listening.
        for _ in 0..<50 {
            if let descriptor = connectOnce() { return descriptor }
            usleep(200_000)
        }

        return nil
    }

    // MARK: - Socket

    private static func makeAddress() -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)

        let pathBytes = socketPath.utf8CString.map { UInt8(bitPattern: $0) }

        guard pathBytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { return nil }

        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: pathBytes) }
        return address
    }

    private static func connectOnce() -> Int32? {
        guard var address = makeAddress() else { return nil }

        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }

        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        guard connected == 0 else {
            close(descriptor)
            return nil
        }

        return descriptor
    }

    static func send(_ request: [String: Any]) -> Reply {
        guard makeAddress() != nil else {
            return failure(
                "invalid_request", "The socket path is too long.",
                hint: "Use a shorter OLLO_SOCKET path."
            )
        }

        guard let descriptor = connectOnce() ?? launchAndConnect() else { return notRunning }
        defer { close(descriptor) }

        return exchange(request, over: descriptor)
    }

    private static func exchange(_ request: [String: Any], over descriptor: Int32) -> Reply {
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

        guard sent else { return notRunning }

        var response = Data()
        var chunk = [UInt8](repeating: 0, count: 65536)

        while true {
            let count = read(descriptor, &chunk, chunk.count)
            if count <= 0 { break }
            response.append(contentsOf: chunk[..<count])
        }

        guard
            let object = try? JSONSerialization.jsonObject(with: response) as? [String: Any],
            object["ok"] is Bool
        else {
            return failure(
                "internal_error", "Ollo did not return a valid response.",
                hint: "Check Ollo's log, then retry."
            )
        }

        return Reply(
            object: object,
            text: String(decoding: response, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}
