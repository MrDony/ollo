import Foundation

enum ScreenshotFileError: LocalizedError {
    case emptyName
    case alreadyExists(String)

    var errorDescription: String? {
        switch self {
        case .emptyName: return "Name can't be empty"
        case .alreadyExists(let name): return "\(name) already exists"
        }
    }
}

/// Rename and trash for library files. Nothing here ever deletes permanently.
enum ScreenshotFileOps {
    /// The file name without its extension, as typed by the user, made safe:
    /// no path separators, no leading dots, no surrounding spaces.
    /// The original extension is always kept.
    static func sanitizedBase(_ input: String, originalExtension: String) -> String? {
        var name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        name = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        if !originalExtension.isEmpty, name.lowercased().hasSuffix("." + originalExtension.lowercased()) {
            name = String(name.dropLast(originalExtension.count + 1))
        }
        while name.hasPrefix(".") { name.removeFirst() }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    static func rename(_ url: URL, to input: String, fileManager: FileManager = .default) throws -> URL {
        let ext = url.pathExtension
        guard let base = sanitizedBase(input, originalExtension: ext) else {
            throw ScreenshotFileError.emptyName
        }
        let fileName = ext.isEmpty ? base : "\(base).\(ext)"
        let destination = url.deletingLastPathComponent().appendingPathComponent(fileName)
        if destination.path == url.path { return url }
        guard !fileManager.fileExists(atPath: destination.path) else {
            throw ScreenshotFileError.alreadyExists(fileName)
        }
        try fileManager.moveItem(at: url, to: destination)
        return destination
    }

    /// Moves to the Trash, so it can be put back from Finder.
    static func trash(_ url: URL, fileManager: FileManager = .default) throws {
        try fileManager.trashItem(at: url, resultingItemURL: nil)
    }
}
