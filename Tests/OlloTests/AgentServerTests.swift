import Darwin
import Foundation
import Testing

@testable import Ollo

private final class BundleToken {}

/// A minimal client, independent of the production CLI.
private func roundTrip(
    path: String,
    request: String,
    appendNewline: Bool = true,
    halfClose: Bool = false
) -> String? {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = path.utf8CString.map { UInt8(bitPattern: $0) }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }

    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    defer { close(fd) }

    var timeout = timeval(tv_sec: 10, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

    let connected = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard connected == 0 else { return nil }

    let payload = Array((request + (appendNewline ? "\n" : "")).utf8)
    _ = payload.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }

    if halfClose { shutdown(fd, SHUT_WR) }

    var response = Data()
    var chunk = [UInt8](repeating: 0, count: 4096)

    while true {
        let count = read(fd, &chunk, chunk.count)
        if count <= 0 { break }
        response.append(contentsOf: chunk[..<count])
    }

    return String(decoding: response, as: UTF8.self)
}

/// Unix socket paths are limited to about 104 bytes, so keep them short.
private func shortSocketPath() -> String {
    "/tmp/ollo-t-\(UUID().uuidString.prefix(8)).sock"
}

@Suite("AgentServer", .serialized)
struct AgentServerTests {
    @Test("A request line gets a response line")
    func echo() async throws {
        let path = shortSocketPath()
        let server = AgentServer(path: path) { data, _ in Data("echo:".utf8) + data }
        try server.start()
        defer { server.stop() }

        #expect(roundTrip(path: path, request: "hello") == "echo:hello\n")
    }

    @Test("The handler sees this process as the peer")
    func peerInfo() async throws {
        let path = shortSocketPath()
        let seen = Recorder<PeerInfo>()
        let server = AgentServer(path: path) { _, peer in
            seen.add(peer)
            return Data("ok".utf8)
        }
        try server.start()
        defer { server.stop() }

        _ = roundTrip(path: path, request: "x")

        let peer = try #require(seen.all.first)
        #expect(peer.pid == getpid())
        #expect(peer.uid == geteuid())
    }

    @Test("The socket is private to the user")
    func permissions() throws {
        let path = shortSocketPath()
        let server = AgentServer(path: path) { _, _ in Data() }
        try server.start()
        defer { server.stop() }

        var info = stat()
        #expect(stat(path, &info) == 0)
        #expect(info.st_mode & 0o777 == 0o600)
    }

    @Test("A second server on the same socket refuses to start")
    func alreadyRunning() throws {
        let path = shortSocketPath()
        let first = AgentServer(path: path) { _, _ in Data() }
        try first.start()
        defer { first.stop() }

        let second = AgentServer(path: path) { _, _ in Data() }

        #expect(throws: AgentServer.StartError.alreadyRunning) {
            try second.start()
        }
        // The first server must still be reachable.
        #expect(AgentServer.isAlive(path: path))
    }

    @Test("A stale file at the socket path is replaced")
    func staleFile() throws {
        let path = shortSocketPath()
        FileManager.default.createFile(atPath: path, contents: Data("stale".utf8))

        let server = AgentServer(path: path) { _, _ in Data("fresh".utf8) }
        try server.start()
        defer { server.stop() }

        #expect(roundTrip(path: path, request: "x") == "fresh\n")
    }

    @Test("A path that is too long is rejected")
    func pathTooLong() {
        let path = "/tmp/" + String(repeating: "a", count: 200) + ".sock"
        let server = AgentServer(path: path) { _, _ in Data() }

        #expect(throws: AgentServer.StartError.pathTooLong) {
            try server.start()
        }
    }

    @Test("A request without a trailing newline is handled when the client closes its side")
    func noNewline() throws {
        let path = shortSocketPath()
        let server = AgentServer(path: path) { data, _ in data }
        try server.start()
        defer { server.stop() }

        #expect(roundTrip(path: path, request: "abc", appendNewline: false, halfClose: true) == "abc\n")
    }

    @Test("An empty connection gets no response")
    func emptyConnection() throws {
        let path = shortSocketPath()
        let server = AgentServer(path: path) { _, _ in Data("never".utf8) }
        try server.start()
        defer { server.stop() }

        #expect(roundTrip(path: path, request: "", appendNewline: false, halfClose: true) == "")
    }

    @Test("stop() removes the socket")
    func stopRemovesSocket() throws {
        let path = shortSocketPath()
        let server = AgentServer(path: path) { _, _ in Data() }
        try server.start()
        server.stop()

        #expect(!FileManager.default.fileExists(atPath: path))
        #expect(!AgentServer.isAlive(path: path))
    }

    @Test("Many simultaneous clients each get their own answer")
    func concurrent() async throws {
        let path = shortSocketPath()
        let server = AgentServer(path: path) { data, _ in
            try? await Task.sleep(nanoseconds: 20_000_000)
            return data
        }
        try server.start()
        defer { server.stop() }

        let replies = await withTaskGroup(of: String?.self) { group in
            for index in 0..<12 {
                group.addTask { roundTrip(path: path, request: "req-\(index)") }
            }

            var all: [String] = []
            for await reply in group { if let reply { all.append(reply) } }
            return all
        }

        #expect(Set(replies) == Set((0..<12).map { "req-\($0)\n" }))
    }

    @Test("A request over the size limit is dropped")
    func oversized() throws {
        let path = shortSocketPath()
        let server = AgentServer(path: path) { _, _ in Data("accepted".utf8) }
        try server.start()
        defer { server.stop() }

        let huge = String(repeating: "a", count: AgentServer.maxRequestBytes + 4096)

        #expect(roundTrip(path: path, request: huge) != "accepted\n")
    }
}

// MARK: - The real command line tool

private struct CLIResult {
    let status: Int32
    let output: String

    var json: [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any]) ?? [:]
    }

    var errorCode: String? {
        (json["error"] as? [String: Any])?["code"] as? String
    }
}

private func cliURL() throws -> URL {
    let products = Bundle(for: BundleToken.self).bundleURL.deletingLastPathComponent()
    let url = products.appendingPathComponent("ollo-cli")

    try #require(
        FileManager.default.isExecutableFile(atPath: url.path),
        "ollo-cli was not built at \(url.path)"
    )

    return url
}

private func runCLI(_ arguments: [String], socket: String) async throws -> CLIResult {
    let process = Process()
    process.executableURL = try cliURL()
    process.arguments = arguments
    process.environment = ["OLLO_SOCKET": socket, "HOME": NSHomeDirectory()]

    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe

    return try await withCheckedThrowingContinuation { continuation in
        process.terminationHandler = { finished in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            continuation.resume(
                returning: CLIResult(
                    status: finished.terminationStatus,
                    output: String(decoding: data, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                )
            )
        }

        do {
            try process.run()
        } catch {
            continuation.resume(throwing: error)
        }
    }
}

@Suite("ollo-cli end to end", .serialized)
struct CLITests {
    private let backend = FakeBackend()
    private let consent = FakeConsent()

    private func startServer() throws -> (AgentServer, String) {
        backend.windowList = [
            TestWindows.window(1, "Google Chrome", "GitHub"),
            TestWindows.window(2, "Google Chrome", "Claude"),
            TestWindows.window(3, "Xcode", "Ollo", onScreen: false),
        ]
        backend.displayList = [
            DisplayInfo(id: 1, isMain: true, isBuiltIn: true, width: 1710, height: 1112, scale: 2)
        ]

        let service = makeService(backend: backend, consent: consent)
        let path = shortSocketPath()
        let server = AgentServer(path: path) { data, peer in
            await service.process(data, peer: peer)
        }
        try server.start()
        return (server, path)
    }

    @Test("list-windows prints the windows as JSON and exits 0")
    func listWindows() async throws {
        let (server, path) = try startServer()
        defer { server.stop() }

        let result = try await runCLI(["list-windows"], socket: path)

        #expect(result.status == 0)
        #expect(result.json["ok"] as? Bool == true)
        #expect((result.json["windows"] as? [[String: Any]])?.count == 3)
    }

    @Test("list-displays works")
    func listDisplays() async throws {
        let (server, path) = try startServer()
        defer { server.stop() }

        let result = try await runCLI(["list-displays"], socket: path)

        #expect(result.status == 0)
        #expect((result.json["displays"] as? [[String: Any]])?.first?["is_main"] as? Bool == true)
    }

    @Test("capture window saves an image and prints its path")
    func captureWindow() async throws {
        let (server, path) = try startServer()
        defer { server.stop(); backend.cleanUp() }

        let result = try await runCLI(
            ["capture", "window", "--app", "xcode", "--client", "test-suite"],
            socket: path
        )

        #expect(result.status == 0)

        let capture = try #require(result.json["capture"] as? [String: Any])
        let file = try #require(capture["path"] as? String)
        #expect(FileManager.default.fileExists(atPath: file))
        #expect(backend.calls.all.contains("captureWindow 3"))
    }

    @Test("capture region sends the rectangle")
    func captureRegion() async throws {
        let (server, path) = try startServer()
        defer { server.stop(); backend.cleanUp() }

        let result = try await runCLI(
            ["capture", "region", "--x", "10", "--y", "20", "--width", "300", "--height", "150",
             "--max-dimension", "100"],
            socket: path
        )

        #expect(result.status == 0)
        #expect(backend.calls.all.contains("captureRegion 300x150"))
        let capture = try #require(result.json["capture"] as? [String: Any])
        #expect(capture["width"] as? Int == 100)
    }

    @Test("An ambiguous window exits 1 with the code")
    func ambiguous() async throws {
        let (server, path) = try startServer()
        defer { server.stop() }

        let result = try await runCLI(["capture", "window", "--app", "chrome"], socket: path)

        #expect(result.status == 1)
        #expect(result.errorCode == "ambiguous_target")
    }

    @Test("A denied request exits 1 with consent_denied")
    func denied() async throws {
        let (server, path) = try startServer()
        defer { server.stop() }
        consent.outcome = .denied

        let result = try await runCLI(["list-windows"], socket: path)

        #expect(result.status == 1)
        #expect(result.errorCode == "consent_denied")
    }

    @Test("A server-side validation error comes back as invalid_request")
    func serverValidation() async throws {
        let (server, path) = try startServer()
        defer { server.stop() }

        let result = try await runCLI(
            ["capture", "region", "--x", "0", "--y", "0", "--width", "100"],
            socket: path
        )

        #expect(result.status == 1)
        #expect(result.errorCode == "invalid_request")
    }

    @Test("Without Ollo running the tool reports ollo_not_running")
    func notRunning() async throws {
        let result = try await runCLI(["list-windows"], socket: shortSocketPath())

        #expect(result.status == 1)
        #expect(result.errorCode == "ollo_not_running")
        #expect((result.json["error"] as? [String: Any])?["hint"] as? String == "Start Ollo, then retry.")
    }

    @Test("Bad arguments are rejected locally, without needing Ollo")
    func badArguments() async throws {
        let socket = shortSocketPath()

        for arguments in [
            ["capture"],
            ["capture", "banana"],
            ["capture", "window", "--window-id", "abc"],
            ["capture", "region", "--x", "nan"],
            ["capture", "window", "--wat", "1"],
            ["capture", "window", "--app"],
            ["frobnicate"],
        ] {
            let result = try await runCLI(arguments, socket: socket)

            #expect(result.status == 1, "\(arguments)")
            #expect(result.errorCode == "invalid_request", "\(arguments): \(result.output)")
        }
    }

    @Test("--help prints usage and exits 0")
    func help() async throws {
        let result = try await runCLI(["--help"], socket: shortSocketPath())

        #expect(result.status == 0)
        #expect(result.output.contains("capture window"))
    }
}
