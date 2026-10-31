import Foundation

enum ScreenshotLibraryService {
    static func loadScreenshots() throws -> [ScreenshotRecord] {
        let config = AppConfig.shared
        let fileManager = FileManager.default

        guard
            let supportDirectory = fileManager.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first
        else {
            throw LibraryError.directoryUnavailable
        }

        let directory =
            supportDirectory
            .appendingPathComponent(
                config.app.name,
                isDirectory: true
            )
            .appendingPathComponent(
                config.storage.directoryName,
                isDirectory: true
            )
        // override directory here with the directory being identified by the user in settings
        guard fileManager.fileExists(atPath: directory.path) else {
            return []
        }

        let fileURLs = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [
                .isRegularFileKey,
                .contentModificationDateKey,
                .fileSizeKey,
            ],
            options: [.skipsHiddenFiles]
        )

        let screenshots = try fileURLs.compactMap {
            url -> ScreenshotRecord? in

            guard
                url.pathExtension.lowercased()
                    == config.storage.imageExtension.lowercased()
            else {
                return nil
            }

            let values = try url.resourceValues(forKeys: [
                .isRegularFileKey,
                .contentModificationDateKey,
                .fileSizeKey,
            ])

            guard values.isRegularFile == true else {
                return nil
            }

            return ScreenshotRecord(
                url: url,
                date: values.contentModificationDate ?? .distantPast,
                fileSize: values.fileSize ?? 0
            )
        }

        return screenshots.sorted {
            $0.date > $1.date
        }
    }

    private enum LibraryError: LocalizedError {
        case directoryUnavailable

        var errorDescription: String? {
            switch self {
            case .directoryUnavailable:
                return "The screenshot directory is unavailable."
            }
        }
    }
}
