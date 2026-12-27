// Sources/Ollo/Agent/ClientIdentity.swift
import Darwin
import Foundation
import Security

struct ProcessDescriptor: Equatable, Sendable {
    let pid: Int32
    let path: String
    /// The command line, starting with argv[0]. Empty if it could not be read.
    var arguments: [String] = []
    var workingDirectory: String?
    /// "team:<Team ID>:<signing identifier>" if the running code is validly signed by a
    /// developer. Unlike the path, it stays the same when the program updates itself.
    var signedKey: String?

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
    /// Older keys that also count as this program, so approvals made before a key scheme
    /// changed still apply.
    var legacyKeys: [String] = []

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

        let identity = identify(chosen)

        return ClientIdentity(
            displayName: identity.name,
            key: identity.key,
            reportedName: reportedName,
            legacyKeys: identity.legacyKeys
        )
    }

    // MARK: - Interpreters

    /// "Always allow python3" would allow every Python script on the Mac. For interpreters
    /// the script is part of the identity.
    private static let interpreterPrefixes = [
        "python", "node", "ruby", "perl", "deno", "bun", "php", "osascript", "rscript",
    ]

    static func isInterpreter(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return interpreterPrefixes.contains { lowered.hasPrefix($0) }
    }

    private static func identify(
        _ process: ProcessDescriptor
    ) -> (name: String, key: String, legacyKeys: [String]) {
        // Interpreters: the script is the program, whoever signed the interpreter.
        if isInterpreter(process.name), let program = programArgument(of: process) {
            return (program.name, "\(process.path) \(program.key)", [])
        }

        // Signed programs keep their identity across updates; the old path-based key
        // still counts, for approvals given before this existed.
        if let signed = process.signedKey {
            return (process.name, signed, [process.path])
        }

        return (process.name, process.path, [])
    }

    /// What the interpreter was asked to run: a script, a module (`-m`), or inline code.
    private static func programArgument(
        of process: ProcessDescriptor
    ) -> (name: String, key: String)? {
        let arguments = Array(process.arguments.dropFirst())
        var index = 0

        while index < arguments.count {
            let argument = arguments[index]

            if argument == "-m", index + 1 < arguments.count {
                return (arguments[index + 1], "-m \(arguments[index + 1])")
            }

            if argument == "-c" || argument == "-e", index + 1 < arguments.count {
                // One-liners differ per code, so the code is part of the key.
                return ("\(argument) code", "\(argument) \(shortHash(arguments[index + 1]))")
            }

            if !argument.hasPrefix("-") {
                let script = absolute(argument, in: process.workingDirectory)
                return ((script as NSString).lastPathComponent, script)
            }

            index += 1
        }

        return nil
    }

    private static func absolute(_ path: String, in directory: String?) -> String {
        guard !path.hasPrefix("/"), let directory else { return path }

        return ((directory as NSString).appendingPathComponent(path) as NSString)
            .standardizingPath
    }

    /// Stable across launches, unlike Swift's `hashValue`.
    private static func shortHash(_ text: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037

        for byte in text.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }

        return String(hash, radix: 16)
    }
}

enum ProcessAncestry {
    static func ancestors(of pid: Int32, maxDepth: Int = 10) -> [ProcessDescriptor] {
        var result: [ProcessDescriptor] = []
        var seen = Set<Int32>()
        var current = pid

        while current > 1, result.count < maxDepth, seen.insert(current).inserted {
            if let path = path(of: current) {
                result.append(
                    ProcessDescriptor(
                        pid: current,
                        path: path,
                        arguments: arguments(of: current),
                        workingDirectory: workingDirectory(of: current),
                        signedKey: CodeIdentity.signedKey(pid: current)
                    )
                )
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

    /// The command line, read from the kernel (`KERN_PROCARGS2`): a 4 byte argument count,
    /// the executable path, padding, then the arguments, each ending in a zero byte.
    static func arguments(of pid: Int32) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0

        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }

        var buffer = [UInt8](repeating: 0, count: size)

        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return [] }

        let count = Int(buffer[0]) | Int(buffer[1]) << 8 | Int(buffer[2]) << 16 | Int(buffer[3]) << 24
        var position = 4

        // The executable path, then the zero padding after it.
        while position < size, buffer[position] != 0 { position += 1 }
        while position < size, buffer[position] == 0 { position += 1 }

        var result: [String] = []

        while result.count < count, position < size {
            var end = position
            while end < size, buffer[end] != 0 { end += 1 }

            result.append(String(decoding: buffer[position..<end], as: UTF8.self))
            position = end + 1
        }

        return result
    }

    private static func workingDirectory(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let expected = Int32(MemoryLayout<proc_vnodepathinfo>.size)

        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, expected) == expected else {
            return nil
        }

        return withUnsafePointer(to: &info.pvi_cdir.vip_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) {
                String(cString: $0)
            }
        }
    }

    private static func parentPID(of pid: Int32) -> Int32? {
        var info = proc_bsdinfo()
        let expected = Int32(MemoryLayout<proc_bsdinfo>.size)
        let written = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, expected)

        return written == expected ? Int32(info.pbi_ppid) : nil
    }
}

/// The code-signing identity of a running process.
enum CodeIdentity {
    /// "team:<Team ID>:<signing identifier>", only if the running code is validly signed by
    /// a developer team. Apple's own programs, ad-hoc and self-signed code have no team and
    /// return nil, so they are identified by path instead.
    static func signedKey(pid: Int32) -> String? {
        var guest: SecCode?
        let attributes = [kSecGuestAttributePid as String: pid] as CFDictionary

        guard
            SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess,
            let guest,
            // The kernel checks the pages of a running process as they load, so a program
            // that was altered after signing fails here instead of keeping a borrowed identity.
            SecCodeCheckValidity(guest, [], nil) == errSecSuccess
        else {
            return nil
        }

        var staticCode: SecStaticCode?
        var information: CFDictionary?

        guard
            SecCodeCopyStaticCode(guest, [], &staticCode) == errSecSuccess,
            let staticCode,
            SecCodeCopySigningInformation(
                staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information
            ) == errSecSuccess,
            let values = information as? [String: Any],
            let team = values[kSecCodeInfoTeamIdentifier as String] as? String,
            let identifier = values[kSecCodeInfoIdentifier as String] as? String
        else {
            return nil
        }

        return "team:\(team):\(identifier)"
    }

    /// A readable name for a stored key, for the Settings list.
    static func displayName(forKey key: String) -> String {
        if key.hasPrefix("team:") {
            return key.split(separator: ":", maxSplits: 2).last.map(String.init) ?? key
        }

        return (key as NSString).lastPathComponent
    }
}
