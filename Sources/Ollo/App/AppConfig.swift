import Foundation

struct AppConfig: Decodable {
    let app: AppSettings
    let storage: StorageSettings
    let capture: CaptureSettings
    let ui: UISettings
    let windowPicker: WindowPickerSettings
    let library: LibrarySettings
    let region: RegionSettings
    let agent: AgentSettings
    let settings: SettingsPageSettings
    let shortcuts: ShortcutSettings
    let copyMode: CopyModeSettings
    let window: WindowSettings
    let controls: Controls

    static let shared: AppConfig = {
        guard
            let url = Bundle.module.url(
                forResource: "app",
                withExtension: "json"
            )
        else {
            fatalError("Could not find bundled app.json")
        }

        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(AppConfig.self, from: data)
        } catch {
            fatalError("Could not load app.json: \(error)")
        }
    }()
}

struct AppSettings: Decodable {
    let name: String
}

struct StorageSettings: Decodable {
    let directoryName: String
    let imageExtension: String
    let fileNamePrefix: String
    let timestampFormat: String
}

struct CaptureSettings: Decodable {
    let successTitle: String
    let successMessage: String
    let failureTitle: String
    let failureMessage: String
    let noDisplayMessage: String
    let saveFailureMessage: String
    let invalidRegionMessage: String
}

struct SettingsPageSettings: Decodable {
    let title: String
    let subtitle: String
    let qualityHeading: String
    let qualityHint: String
    let lowTitle: String
    let lowDetail: String
    let mediumTitle: String
    let mediumDetail: String
    let highTitle: String
    let highDetail: String
    let openHint: String
}

struct AgentSettings: Decodable {
    /// Advice returned with each failure code, keyed by the code's raw value.
    let hints: [String: String]
}

struct RegionSettings: Decodable {
    let hint: String
    let cancelButton: String
    let captureButton: String
}

struct UISettings: Decodable {
    let confirmationButton: String
    let toastShownTime: UInt64
}

struct WindowPickerSettings: Decodable {
    let title: String
    let description: String
    let loadingMessage: String
    let emptyMessage: String
    let loadFailureMessage: String
    let captureButton: String
    let cancelButton: String
    let applicationFallback: String
    let untitledWindow: String
    let refreshButton: String
    let thumbnailLoadingMessage: String
    let selectionHint: String
    let otherDesktopBadge: String
}

struct LibrarySettings: Decodable {
    let title: String
    let emptyTitle: String
    let emptyMessage: String
    let refreshButton: String
    let copyButton: String
    let revealButton: String
    let previewPlaceholder: String
    let loadFailureTitle: String
    let loadFailureMessage: String
    let dateLabel: String
    let fileSizeLabel: String
    let closeButton: String
    let pageSize: Int
}

struct ShortcutSettings: Decodable {
    let showOlloKey: String
    let captureScreenKey: String
    let modifierKeys: [String]
    let showOlloModifiers: [String]
}

struct CopyModeSettings: Decodable {
    let enabledLabel: String
    let disabledLabel: String
    let enabledMessage: String
    let disabledMessage: String
    let copiedMessage: String
    let copyFailureMessage: String
    let shortcutKey: String
    let shortcutModifiers: [String]
}

struct WindowSettings: Decodable {
    let minWidth: Int
    let minHeight: Int
}

struct Controls: Decodable {
    let directionUp: String
    let directionDown: String
    let directionLeft: String
    let directionRight: String
    let directionBack: String
}
