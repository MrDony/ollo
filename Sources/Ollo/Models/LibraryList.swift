import Foundation

/// Which screenshots the library shows, and in what order.
enum LibraryList {
    struct Item: Identifiable {
        let record: ScreenshotRecord
        /// An edited copy shown under its original.
        let isEdit: Bool
        /// The date section it belongs to: an edit stays with its original.
        let sectionDate: Date

        var id: String { record.id }
    }

    /// "name edited.png" or "name edited 2.png" → "name"; nil for anything else.
    static func originalBase(of fileName: String) -> String? {
        let base = (fileName as NSString).deletingPathExtension
        guard let range = base.range(of: #" edited( \d+)?$"#, options: .regularExpression) else {
            return nil
        }
        return String(base[..<range.lowerBound])
    }

    /// Matches on the file name or on the text inside the screenshot.
    static func matches(_ record: ScreenshotRecord, query: String, text: String?) -> Bool {
        query.isEmpty
            || record.fileName.localizedCaseInsensitiveContains(query)
            || text?.localizedCaseInsensitiveContains(query) == true
    }

    /// The line of `text` containing `query`, to show why a screenshot matched.
    static func snippet(in text: String, matching query: String) -> String? {
        guard !query.isEmpty else { return nil }
        return text.split(separator: "\n")
            .first { $0.localizedCaseInsensitiveContains(query) }
            .map { String($0).trimmingCharacters(in: .whitespaces) }
    }

    /// `records` are newest first. Edited copies move directly under their original.
    static func arranged(_ records: [ScreenshotRecord]) -> [Item] {
        func base(_ record: ScreenshotRecord) -> String {
            (record.fileName as NSString).deletingPathExtension
        }
        let present = Set(records.map(base))
        var edits: [String: [ScreenshotRecord]] = [:]
        for record in records {
            if let original = originalBase(of: record.fileName), present.contains(original) {
                edits[original, default: []].append(record)
            }
        }

        var items: [Item] = []
        func append(_ record: ScreenshotRecord, isEdit: Bool, date: Date) {
            items.append(Item(record: record, isEdit: isEdit, sectionDate: date))
            // Removing as we go means two files with one base name cannot list an edit twice.
            for edit in edits.removeValue(forKey: base(record)) ?? [] {
                append(edit, isEdit: true, date: date)
            }
        }
        for record in records {
            if let original = originalBase(of: record.fileName), present.contains(original) { continue }
            append(record, isEdit: false, date: record.date)
        }
        return items
    }
}
