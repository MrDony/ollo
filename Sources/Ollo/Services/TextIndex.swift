import Foundation

/// The text found in each screenshot, remembered between launches so every file is read once.
/// It can hold anything that was on screen, so the file is readable by this user only.
actor TextIndex {
    static let shared = TextIndex(fileURL: defaultURL)

    static var defaultURL: URL {
        StorageLocation.defaultDirectory.deletingLastPathComponent()
            .appendingPathComponent("text-index.json")
    }

    private let fileURL: URL
    private let recognize: @Sendable (URL) throws -> String
    private var entries: [String: String]

    init(
        fileURL: URL,
        recognize: @escaping @Sendable (URL) throws -> String = { try TextRecognizer.text(at: $0) }
    ) {
        self.fileURL = fileURL
        self.recognize = recognize
        entries =
            (try? Data(contentsOf: fileURL))
            .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    /// Size and modification time identify a file's content, so a rename needs no re-reading.
    static func key(for url: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
            let size = values.fileSize, let date = values.contentModificationDate
        else { return nil }
        return "\(size)-\(date.timeIntervalSince1970)"
    }

    /// Text already known for these files, by URL.
    func known(for urls: [URL]) -> [URL: String] {
        var result: [URL: String] = [:]
        for url in urls {
            if let key = Self.key(for: url), let text = entries[key] { result[url] = text }
        }
        return result
    }

    /// The text of one file, reading it now if it is new.
    func text(for url: URL) -> String? {
        guard let key = Self.key(for: url) else { return nil }
        if let text = entries[key] { return text }
        guard let text = try? recognize(url) else { return nil }
        entries[key] = text
        return text
    }

    /// Writes the index, keeping only entries for files that still exist.
    func save(keeping urls: [URL]) {
        let live = Set(urls.compactMap(Self.key(for:)))
        entries = entries.filter { live.contains($0.key) }
        guard let data = try? JSONEncoder().encode(entries) else { return }
        let manager = FileManager.default
        try? manager.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
        try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
