// Sources/OlloCLI/OlloClient.swift
import Darwin
import Foundation

/// Sends one request to the running Ollo app and returns its one-line reply.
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

    static func send(_ request: [String: Any]) -> Reply {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)

        let pathBytes = socketPath.utf8CString.map { UInt8(bitPattern: $0) }

        guard pathBytes.count <= MemoryLayout.size(ofValue: address.sun_path) else {
            return failure(
                "invalid_request", "The socket path is too long.",
                hint: "Use a shorter OLLO_SOCKET path."
            )
        }

        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: pathBytes) }

        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return notRunning }
        defer { close(descriptor) }

        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        guard connected == 0 else { return notRunning }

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
