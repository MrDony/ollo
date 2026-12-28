import Foundation

/// Where the bundled resources live.
///
/// SwiftPM's generated `Bundle.module` looks next to the app (the root of `Ollo.app`),
/// which code signing rejects, or at the build folder, which only exists on the machine
/// that built it. A packaged app keeps them in `Contents/Resources` instead.
enum AppResources {
    static let bundle: Bundle = {
        if let url = Bundle.main.resourceURL?.appendingPathComponent("Ollo_Ollo.bundle"),
            let bundle = Bundle(url: url)
        {
            return bundle
        }

        return Bundle.module
    }()
}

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
    let menuBar: MenuBarSettings
    let activity: ActivitySettings
    let copyMode: CopyModeSettings
    let window: WindowSettings
    let controls: Controls

    static let shared: AppConfig = {
        guard
            let url = AppResources.bundle.url(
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

struct ActivitySettings: Decodable {
    let filterAll: String
    let filterCaptures: String
    let filterFailures: String
    let showFile: String
    let timeColumn: String
    let programColumn: String
    let actionColumn: String
    let targetColumn: String
    let resultColumn: String
    let capture: String
    let listWindows: String
    let listDisplays: String
    let empty: String
    let keysHint: String
}

struct MenuBarSettings: Decodable {
    let open: String
    let capture: String
    let library: String
    let settings: String
    let quit: String
}

struct SettingsPageSettings: Decodable {
    let formatLabel: String
    let cursorLabel: String
    let folderLabel: String
    let folderDefault: String
    let folderChoose: String
    let folderReset: String
    let folderPrompt: String
    let generalHeading: String
    let loginLabel: String
    let menuBarLabel: String
    let shortcutsHeading: String
    let openShortcutLabel: String
    let captureShortcutLabel: String
    let shortcutChange: String
    let shortcutRecording: String
    let shortcutNeedsModifier: String
    let shortcutAlreadyUsed: String
    let shortcutRefused: String
    let on: String
    let off: String
    let captureHeading: String
    let qualityLabel: String
    let lowTitle: String
    let mediumTitle: String
    let highTitle: String
    let aiAccessHeading: String
    let aiAccessEmpty: String
    let aiAccessRevoke: String
    let blockedHeading: String
    let blockedBuiltIn: String
    let blockedAddLabel: String
    let blockedPlaceholder: String
    let blockedRemove: String
    let auditHeading: String
    let auditOpen: String
    let keysHint: String
    let openHint: String
}

struct AgentSettings: Decodable {
    /// Apps AI programs can never see or capture. Entries with a dot are bundle ID prefixes;
    /// the others are app names.
    let blockedApps: [String]
    let captureToastTitle: String
    let captureToastMessage: String
    let consent: AgentConsentSettings
    /// Advice returned with each failure code, keyed by the code's raw value.
    let hints: [String: String]
}

struct AgentConsentSettings: Decodable {
    let title: String
    let subtitle: String
    let programLabel: String
    let reportedAs: String
    let allowOnce: String
    let alwaysAllow: String
    let deny: String
    let summaryListWindows: String
    let summaryListDisplays: String
    let summaryCaptureWindow: String
    let summaryCaptureDisplay: String
    let summaryCaptureRegion: String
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
