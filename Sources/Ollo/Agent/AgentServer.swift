// Sources/Ollo/Agent/AgentServer.swift
import Darwin
import Foundation

struct PeerInfo: Equatable, Sendable {
    let pid: Int32
    let uid: UInt32
}

enum AgentSocket {
    /// `~/Library/Application Support/Ollo/ollo.sock`
    static var defaultPath: String {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.path ?? (NSHomeDirectory() + "/Library/Application Support")

        return support + "/" + AppConfig.shared.app.name + "/ollo.sock"
    }
}

/// A Unix domain socket server. One connection carries one request line and one
/// response line. Only the current user can connect: the directory is 0700, the
/// socket is 0600, and the peer's uid is checked again on every connection.
final class AgentServer: @unchecked Sendable {
    typealias Handler = @Sendable (Data, PeerInfo) async -> Data

    enum StartError: Error, Equatable {
        case pathTooLong
        case alreadyRunning
        case socket(Int32)
        case bind(Int32)
        case listen(Int32)
    }

    /// Requests larger than this are dropped.
    static let maxRequestBytes = 1 << 20

    private let path: String
    private let handler: Handler
    private let queue = DispatchQueue(label: "ollo.agent.server")
    private var listenerFD: Int32 = -1
    private var source: DispatchSourceRead?

    init(path: String, handler: @escaping Handler) {
        self.path = path
        self.handler = handler
    }

    func start() throws {
        guard !Self.isAlive(path: path) else { throw StartError.alreadyRunning }

        let directory = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(
            atPath: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        // Nothing is listening, so any file here is a stale leftover.
        unlink(path)

        var address = try Self.makeAddress(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw StartError.socket(errno) }

        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        guard bound == 0 else {
            let code = errno
            close(fd)
            throw StartError.bind(code)
        }

        chmod(path, 0o600)

        guard listen(fd, 16) == 0 else {
            let code = errno
            close(fd)
            unlink(path)
            throw StartError.listen(code)
        }

        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptPending() }
        source.setCancelHandler { close(fd) }

        listenerFD = fd
        self.source = source
        source.resume()
    }

    func stop() {
        source?.cancel()
        source = nil
        listenerFD = -1
        unlink(path)
    }

    // MARK: - Connections

    private func acceptPending() {
        while true {
            let client = accept(listenerFD, nil, nil)
            guard client >= 0 else { return }

            handleConnection(client)
        }
    }

    private func handleConnection(_ client: Int32) {
        // Accepted sockets can inherit the listener's non-blocking flag.
        _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)

        var noSigPipe: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var timeout = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        guard let peer = Self.peer(of: client), peer.uid == geteuid() else {
            close(client)
            return
        }

        let handler = self.handler

        DispatchQueue.global(qos: .userInitiated).async {
            guard let request = Self.readLine(from: client) else {
                close(client)
                return
            }

            Task {
                var reply = await handler(request, peer)
                reply.append(0x0A)
                Self.writeAll(reply, to: client)
                close(client)
            }
        }
    }

    // MARK: - Socket helpers

    static func isAlive(path: String) -> Bool {
        guard var address = try? makeAddress(path) else { return false }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        return result == 0
    }

    private static func makeAddress(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)

        let bytes = path.utf8CString.map { UInt8(bitPattern: $0) }
        let capacity = MemoryLayout.size(ofValue: address.sun_path)

        guard bytes.count <= capacity else { throw StartError.pathTooLong }

        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
        }

        return address
    }

    private static func peer(of fd: Int32) -> PeerInfo? {
        var uid: uid_t = 0
        var gid: gid_t = 0

        guard getpeereid(fd, &uid, &gid) == 0 else { return nil }

        // SOL_LOCAL = 0, LOCAL_PEERPID = 0x002 (sys/un.h)
        var pid: pid_t = 0
        var length = socklen_t(MemoryLayout<pid_t>.size)

        guard getsockopt(fd, 0, 0x002, &pid, &length) == 0 else { return nil }

        return PeerInfo(pid: pid, uid: uid)
    }

    /// Reads up to the first newline, or to end of input.
    private static func readLine(from fd: Int32) -> Data? {
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)

        while data.count <= maxRequestBytes {
            let count = read(fd, &chunk, chunk.count)

            if count < 0 { return nil }
            if count == 0 { break }

            if let newline = chunk[..<count].firstIndex(of: 0x0A) {
                data.append(contentsOf: chunk[..<newline])
                return data.isEmpty ? nil : data
            }

            data.append(contentsOf: chunk[..<count])
        }

        return data.isEmpty || data.count > maxRequestBytes ? nil : data
    }

    private static func writeAll(_ data: Data, to fd: Int32) {
        data.withUnsafeBytes { raw in
            var offset = 0

            while offset < raw.count {
                let written = write(fd, raw.baseAddress! + offset, raw.count - offset)
                if written <= 0 { return }
                offset += written
            }
        }
    }
}
