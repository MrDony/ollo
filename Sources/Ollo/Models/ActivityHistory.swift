import Foundation

/// The AI activity log, read back for showing.
enum ActivityHistory {
    enum Filter: CaseIterable {
        case all, captures, failures

        func includes(_ entry: AuditEntry) -> Bool {
            switch self {
            case .all: true
            case .captures: entry.command == "capture" && entry.outcome == "ok"
            case .failures: entry.outcome != "ok"
            }
        }
    }

    /// Newest first. Lines that do not parse (a half-written last line) are skipped.
    static func load(from url: URL, limit: Int = 500) -> [AuditEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        return Array(
            data.split(separator: 0x0A)
                .reversed()
                .lazy
                .compactMap { try? decoder.decode(AuditEntry.self, from: Data($0)) }
                .prefix(limit))
    }

    /// What was asked for, without the words the action column already says.
    static func target(of entry: AuditEntry) -> String {
        guard entry.command == "capture" else { return "" }

        let prefix = "Capture a window: "
        return entry.detail.hasPrefix(prefix)
            ? String(entry.detail.dropFirst(prefix.count)) : entry.detail
    }

    /// "OK", or the error code in words.
    static func result(of entry: AuditEntry) -> String {
        guard entry.outcome != "ok" else { return "OK" }

        let words = entry.outcome.replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    static func time(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = calendar.isDate(date, inSameDayAs: now) ? "HH:mm:ss" : "d MMM HH:mm"
        return formatter.string(from: date)
    }
}
