// Sources/Ollo/Agent/AuditLog.swift
import Foundation

/// One request from an AI program, and what Ollo did with it.
struct AuditEntry: Codable, Equatable, Sendable {
    var time: Date
    /// Name of the program that asked.
    var client: String
    /// Executable path of that program.
    var program: String
    var command: String
    /// What was asked for, or what was captured.
    var detail: String
    /// "ok", or the error code that was returned.
    var outcome: String
    /// The saved image, for captures.
    var path: String?
}

protocol AuditLog: Sendable {
    func record(_ entry: AuditEntry)
}

struct NoAuditLog: AuditLog {
    func record(_ entry: AuditEntry) {}
}

/// Appends one JSON object per line. The file is private to the user and is moved aside
/// when it grows past `maxBytes`, so it cannot grow without limit. Images are never
/// stored here, only where they were saved.
final class FileAuditLog: AuditLog, @unchecked Sendable {
    static var defaultURL: URL {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")

        return
            support
            .appendingPathComponent(AppConfig.shared.app.name, isDirectory: true)
            .appendingPathComponent("ai-activity.jsonl")
    }

    private let url: URL
    private let maxBytes: Int
    private let lock = NSLock()

    init(url: URL = FileAuditLog.defaultURL, maxBytes: Int = 5_000_000) {
        self.url = url
        self.maxBytes = maxBytes
    }

    func record(_ entry: AuditEntry) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]

        guard var line = try? encoder.encode(entry) else { return }
        line.append(0x0A)

        lock.lock()
        defer { lock.unlock() }

        let fileManager = FileManager.default

        do {
            try fileManager.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            rotateIfNeeded()

            if !fileManager.fileExists(atPath: url.path) {
                fileManager.createFile(
                    atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
            }

            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }

            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } catch {
            print("Ollo (AuditLog.swift): could not write the activity log: \(error)")
        }
    }

    private func rotateIfNeeded() {
        let size =
            (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0

        guard size > maxBytes else { return }

        let archive = url.appendingPathExtension("1")
        try? FileManager.default.removeItem(at: archive)
        try? FileManager.default.moveItem(at: url, to: archive)
    }
}
