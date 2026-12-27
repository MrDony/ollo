// Sources/Ollo/Agent/ClientIdentity.swift
import Darwin
import Foundation

struct ProcessDescriptor: Equatable, Sendable {
    let pid: Int32
    let path: String

    var name: String { (path as NSString).lastPathComponent }
}

/// The program on whose behalf a request arrives.
///
/// The process that connects to the socket is always the `ollo` command line tool,
/// so the interesting program is one of its ancestors (for example `claude`).
struct ClientIdentity: Equatable, Sendable {
    let displayName: String
    /// Executable path of the program that asked. "Always allow" remembers this.
    let key: String
    /// What the client says it is. Shown for context, never used for decisions.
    let reportedName: String?

    /// Wrappers that sit between a program and the `ollo` tool.
    private static let transparentNames: Set<String> = [
        "ollo", "ollo-cli", "zsh", "bash", "sh", "fish", "dash", "env", "login",
        "sudo", "xargs", "tmux", "screen", "script", "time",
    ]

    /// `ancestors` is ordered nearest first, starting with the connecting process.
    static func resolve(
        ancestors: [ProcessDescriptor],
        reportedName: String?
    ) -> ClientIdentity {
        let chosen = ancestors.first { !transparentNames.contains($0.name) } ?? ancestors.last

        guard let chosen else {
            return ClientIdentity(
                displayName: reportedName ?? "Unknown program",
                key: "unknown",
                reportedName: reportedName
            )
        }

        return ClientIdentity(
            displayName: chosen.name,
            key: chosen.path,
            reportedName: reportedName
        )
    }
}

enum ProcessAncestry {
    static func ancestors(of pid: Int32, maxDepth: Int = 10) -> [ProcessDescriptor] {
        var result: [ProcessDescriptor] = []
        var seen = Set<Int32>()
        var current = pid

        while current > 1, result.count < maxDepth, seen.insert(current).inserted {
            if let path = path(of: current) {
                result.append(ProcessDescriptor(pid: current, path: path))
            }

            guard let parent = parentPID(of: current) else { break }
            current = parent
        }

        return result
    }

    private static func path(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))

        guard length > 0 else { return nil }

        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func parentPID(of pid: Int32) -> Int32? {
        var info = proc_bsdinfo()
        let expected = Int32(MemoryLayout<proc_bsdinfo>.size)
        let written = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, expected)

        return written == expected ? Int32(info.pbi_ppid) : nil
    }
}
