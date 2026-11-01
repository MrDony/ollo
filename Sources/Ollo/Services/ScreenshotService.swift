import AppKit
import CoreGraphics
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

struct WindowCaptureOption: Identifiable {
    let window: SCWindow

    var id: CGWindowID { window.windowID }

    var applicationName: String {
        window.owningApplication?.applicationName ?? "Unknown Application"
    }

    var title: String {
        let windowTitle =
            window.title?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        return windowTitle.isEmpty ? "Untitled Window" : windowTitle
    }
}

enum ScreenshotService {
    static func captureMainDisplay() async throws -> URL {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )

        guard
            let display =
                content.displays.first(where: {
                    $0.displayID == CGMainDisplayID()
                }) ?? content.displays.first
        else {
            throw CaptureError.noDisplay
        }

        let olloProcessID = ProcessInfo.processInfo.processIdentifier

        let olloWindows = content.windows.filter { window in
            window.owningApplication?.processID == olloProcessID
        }

        let filter = SCContentFilter(
            display: display,
            excludingWindows: olloWindows
        )

        let configuration = SCStreamConfiguration()
        configuration.width = display.width
        configuration.height = display.height
        configuration.showsCursor = false

        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )

        return try save(image)
    }

    static func availableWindows() async throws -> [WindowCaptureOption] {
        let content = try await SCShareableContent.excludingDesktopWindows(
            true,
            onScreenWindowsOnly: true
        )

        return content.windows
            .filter { window in
                // Ignore windows that are not actually visible.
                guard window.isOnScreen,
                    window.frame.width > 100,
                    window.frame.height > 60,
                    let app = window.owningApplication
                else {
                    return false
                }

                // Only show windows belonging to regular user-facing apps.
                // Excludes menu bar extras, Control Centre, and background apps.
                return app.applicationName != "Control Centre"
                    && app.applicationName != "Dock"
                    && app.applicationName != "Ollo" // itself
                    && app.applicationName != "WindowManager"
                    && app.applicationName != "loginwindow"
                    && app.applicationName != "Notification Centre"
                    && app.applicationName != "com.apple.notificationcenterui"
                    && app.bundleIdentifier != "com.apple.dock"
                    && app.bundleIdentifier != "com.apple.controlcenter"
            }
            .map { WindowCaptureOption(window: $0) }
            .sorted {
                if $0.applicationName != $1.applicationName {
                    return $0.applicationName.localizedCaseInsensitiveCompare(
                        $1.applicationName
                    ) == .orderedAscending
                }

                return $0.title.localizedCaseInsensitiveCompare(
                    $1.title
                ) == .orderedAscending
            }
    }

    @MainActor
    static func captureWindowThumbnail(
        _ option: WindowCaptureOption
    ) async throws -> CGImage {
        let window = option.window

        let filter = SCContentFilter(
            desktopIndependentWindow: window
        )

        let configuration = SCStreamConfiguration()

        // Keep the thumbnail lightweight while preserving its aspect ratio.
        let maximumDimension = 480.0
        let scale = min(
            maximumDimension / window.frame.width,
            maximumDimension / window.frame.height,
            1.0
        )

        configuration.width = max(1, Int(window.frame.width * scale))
        configuration.height = max(1, Int(window.frame.height * scale))
        configuration.showsCursor = false

        return try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
    }

    @MainActor
    static func captureWindow(_ option: WindowCaptureOption) async throws -> URL {
        let window = option.window

        let filter = SCContentFilter(
            desktopIndependentWindow: window
        )

        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int(window.frame.width))
        configuration.height = max(1, Int(window.frame.height))
        configuration.showsCursor = false

        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )

        return try save(image)
    }

    private static func save(_ image: CGImage) throws -> URL {
        let config = AppConfig.shared
        let fileManager = FileManager.default

        guard
            let supportDirectory = fileManager.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first
        else {
            throw CaptureError.saveFailed
        }

        let directory =
            supportDirectory
            .appendingPathComponent(config.app.name, isDirectory: true)
            .appendingPathComponent(
                config.storage.directoryName,
                isDirectory: true
            )

        // override directory here with the directory being identified by the user in settings
        do {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        } catch {
            throw CaptureError.saveFailed
        }

        let formatter = DateFormatter()
        formatter.dateFormat = config.storage.timestampFormat

        let timestamp = formatter.string(from: Date())
        let uniqueSuffix = UUID().uuidString.prefix(8)

        let fileName =
            "\(config.storage.fileNamePrefix)-\(timestamp)-\(uniqueSuffix).\(config.storage.imageExtension)"
        let destinationURL = directory.appendingPathComponent(fileName)

        guard
            let destination = CGImageDestinationCreateWithURL(
                destinationURL as CFURL,
                UTType.png.identifier as CFString,
                1,
                nil
            )
        else {
            throw CaptureError.saveFailed
        }

        CGImageDestinationAddImage(destination, image, nil)

        guard CGImageDestinationFinalize(destination) else {
            throw CaptureError.saveFailed
        }

        return destinationURL
    }

    private enum CaptureError: LocalizedError {
        case noDisplay
        case saveFailed

        var errorDescription: String? {
            switch self {
            case .noDisplay:
                return AppConfig.shared.capture.noDisplayMessage
            case .saveFailed:
                return AppConfig.shared.capture.saveFailureMessage
            }
        }
    }
}
