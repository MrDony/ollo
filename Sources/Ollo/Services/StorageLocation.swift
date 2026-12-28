import Foundation

/// Where screenshots live: the folder chosen in Settings, or Ollo's own folder.
enum StorageLocation {
    static var defaultDirectory: URL {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return support
            .appendingPathComponent(AppConfig.shared.app.name, isDirectory: true)
            .appendingPathComponent(AppConfig.shared.storage.directoryName, isDirectory: true)
    }

    /// The chosen folder if it still exists, otherwise the default one.
    static func directory(settings: SettingsStore = .shared, fileManager: FileManager = .default) -> URL {
        if let path = settings.screenshotFolder {
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return defaultDirectory
    }

    static func isCustom(settings: SettingsStore = .shared) -> Bool {
        directory(settings: settings).path != defaultDirectory.path
    }
}
