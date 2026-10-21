import Foundation

struct AppConfig: Decodable {
    let app: AppSettings
    let storage: StorageSettings
    let capture: CaptureSettings
    let ui: UISettings
    let windowPicker: WindowPickerSettings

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
}

struct UISettings: Decodable {
    let confirmationButton: String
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
}
