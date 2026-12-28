import Foundation
import Testing

@testable import Ollo

@Suite("AI activity history")
struct ActivityHistoryTests {
    private func entry(
        _ command: String, _ outcome: String, detail: String = "", at seconds: Double = 0
    ) -> AuditEntry {
        AuditEntry(
            time: Date(timeIntervalSince1970: seconds), client: "tool", program: "/bin/tool",
            command: command, detail: detail, outcome: outcome, path: nil)
    }

    @Test("Reads what the log wrote, newest first, skipping broken lines")
    func load() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ollo-activity-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }

        let log = FileAuditLog(url: url)
        log.record(entry("list-windows", "ok", at: 10))
        log.record(entry("capture", "not_found", at: 20))

        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{\"half".utf8))
        try handle.close()

        let entries = ActivityHistory.load(from: url)
        #expect(entries.map(\.command) == ["capture", "list-windows"])
        #expect(ActivityHistory.load(from: url, limit: 1).count == 1)
    }

    @Test("A missing log is an empty history")
    func missing() {
        #expect(ActivityHistory.load(from: URL(fileURLWithPath: "/nonexistent/log")).isEmpty)
    }

    @Test("Filters separate captures from failures")
    func filters() {
        let entries = [
            entry("list-windows", "ok"), entry("capture", "ok"), entry("capture", "not_found"),
        ]

        #expect(entries.filter(ActivityHistory.Filter.all.includes).count == 3)
        #expect(entries.filter(ActivityHistory.Filter.captures.includes) == [entries[1]])
        #expect(entries.filter(ActivityHistory.Filter.failures.includes) == [entries[2]])
    }

    @Test("Codes and requests are put into words")
    func words() {
        let failed = entry("capture", "not_found", detail: "Capture a window: Notes")
        #expect(ActivityHistory.result(of: failed) == "Not found")
        #expect(ActivityHistory.target(of: failed) == "Notes")
        #expect(ActivityHistory.target(of: entry("list-windows", "ok", detail: "See…")) == "")
    }
}
