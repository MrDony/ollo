// /Sources/Ollo/Services/ScreenshotService.swift
import AppKit
import CoreGraphics
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

struct WindowCaptureOption: Identifiable {
    let window: SCWindow

    var id: CGWindowID { window.windowID }

    /// False for windows on other desktops (Spaces) or minimized.
    var isOnCurrentDesktop: Bool { window.isOnScreen }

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

struct DisplayCaptureOption: Identifiable {
    let display: SCDisplay

    var id: CGDirectDisplayID {
        display.displayID
    }

    var isMainDisplay: Bool {
        display.displayID == CGMainDisplayID()
    }

    var isBuiltIn: Bool {
        CGDisplayIsBuiltin(display.displayID) != 0
    }

    var isExternal: Bool {
        !isBuiltIn
    }

    var name: String {
        isBuiltIn ? "Built-in Display" : "External Display"
    }

    var resolution: String {
        "\(display.width) × \(display.height)"
    }

    var detail: String {
        [
            isMainDisplay ? "Main display" : nil,
            isBuiltIn ? "Internal" : "External monitor",
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }
}

enum ScreenshotService {
    static func captureMainDisplayImage(
        excluding blocked: AppDenylist = .none
    ) async throws -> CGImage {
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

        let filter = SCContentFilter(
            display: display,
            excludingWindows: windowsToHide(in: content, blocked: blocked)
        )

        let configuration = SCStreamConfiguration()
        let size = outputPixelSize(of: filter)
        configuration.width = size.width
        configuration.height = size.height
        configuration.showsCursor = SettingsStore.shared.showsCursor

        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )

        return image
    }

    static func captureMainDisplay() async throws -> URL {
        try await waitForDelay()
        return try save(try await captureMainDisplayImage())
    }

    /// Before the captures a person asks for. A second request during a countdown is
    /// dropped silently.
    private static func waitForDelay() async throws {
        if await !CaptureDelay.wait() { throw CancellationError() }
    }

    /// The area last selected by hand, again.
    static func captureLastRegion() async throws -> URL {
        guard let last = SettingsStore.shared.lastRegion else { throw CaptureError.noLastRegion }
        try await waitForDelay()
        return try save(
            try await captureRegionImage(displayID: last.displayID, rect: last.rect))
    }

    /// Captures a rectangle of one display, excluding Ollo's own windows
    /// (launcher and selection overlay), at the display's native pixel density.
    static func captureRegion(_ selection: RegionSelection) async throws -> URL {
        SettingsStore.shared.lastRegion = LastRegion(
            displayID: selection.displayID, rect: selection.displayRelativeRect)
        try await waitForDelay()
        return try save(
            try await captureRegionImage(
                displayID: selection.displayID,
                rect: selection.displayRelativeRect
            )
        )
    }

    /// `rect` is in points, relative to the display, with a top-left origin.
    static func captureRegionImage(
        displayID: CGDirectDisplayID,
        rect: CGRect,
        excluding blocked: AppDenylist = .none
    ) async throws -> CGImage {
        guard rect.width >= 1, rect.height >= 1 else {
            throw CaptureError.invalidRegion
        }

        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )

        guard
            let display = content.displays.first(where: {
                $0.displayID == displayID
            })
        else {
            throw CaptureError.noDisplay
        }

        // The region must lie inside the display.
        guard
            rect.minX >= 0, rect.minY >= 0,
            rect.maxX <= CGFloat(display.width),
            rect.maxY <= CGFloat(display.height)
        else {
            throw CaptureError.invalidRegion
        }

        let filter = SCContentFilter(
            display: display,
            excludingWindows: windowsToHide(in: content, blocked: blocked)
        )

        let size = SettingsStore.shared.captureQuality.outputSize(
            points: rect.size,
            scale: Double(filter.pointPixelScale)
        )

        let configuration = SCStreamConfiguration()
        configuration.sourceRect = rect
        configuration.width = size.width
        configuration.height = size.height
        configuration.showsCursor = SettingsStore.shared.showsCursor

        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )

        return image
    }

    static func availableWindows() async throws -> [WindowCaptureOption] {
        // Include windows that are not on the current desktop (other Spaces,
        // minimized). ScreenCaptureKit can still capture them.
        let content = try await SCShareableContent.excludingDesktopWindows(
            true,
            onScreenWindowsOnly: false
        )

        return content.windows
            .filter { window in
                guard window.frame.width > 100,
                    window.frame.height > 60,
                    let app = window.owningApplication
                else {
                    return false
                }

                // Off-screen windows include many helper windows (autofill,
                // toolbars, popovers) that render nothing. Keep only normal,
                // titled windows.
                if !window.isOnScreen {
                    let title =
                        window.title?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                    // A full-screen video is often an untitled window on a
                    // Space of its own, so size keeps it in the list.
                    guard window.windowLayer == 0,
                        !title.isEmpty
                            || DisplayGeometry.fillsDisplay(
                                window.frame.size, displays: content.displays.map(\.frame.size))
                    else {
                        return false
                    }
                }

                // Only show windows belonging to regular user-facing apps.
                // Excludes menu bar extras, Control Centre, and background apps.
                return app.applicationName != "Control Centre"
                    && app.applicationName != "Dock"
                    && app.applicationName != "Ollo"  // itself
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
    static func captureWindowImage(_ option: WindowCaptureOption) async throws -> CGImage {
        let window = option.window

        let filter = SCContentFilter(
            desktopIndependentWindow: window
        )

        let configuration = SCStreamConfiguration()
        let size = outputPixelSize(of: filter)
        configuration.width = max(1, size.width)
        configuration.height = max(1, size.height)
        configuration.showsCursor = SettingsStore.shared.showsCursor

        return try await image(
            of: window, filter: filter, configuration: configuration)
    }

    /// ScreenCaptureKit first; the older call for a window it refuses.
    @MainActor
    private static func image(
        of window: SCWindow,
        filter: SCContentFilter,
        configuration: SCStreamConfiguration
    ) async throws -> CGImage {
        do {
            return try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: configuration
            )
        } catch {
            guard let fallback = LegacyWindowCapture.image(of: window.windowID) else {
                throw error
            }

            // To the size that was asked of ScreenCaptureKit.
            return ImageResizer.downscale(
                fallback, maxDimension: max(configuration.width, configuration.height))
        }
    }

    @MainActor
    static func captureWindow(_ option: WindowCaptureOption) async throws -> URL {
        try await waitForDelay()
        return try save(try await captureWindowImage(option))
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
        configuration.showsCursor = SettingsStore.shared.showsCursor

        return try await image(
            of: window, filter: filter, configuration: configuration)
    }


    static func availableDisplays() async throws -> [DisplayCaptureOption] {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )

        return content.displays
            .map { DisplayCaptureOption(display: $0) }
            .sorted {
                if $0.isMainDisplay != $1.isMainDisplay {
                    return $0.isMainDisplay
                }

                return $0.id < $1.id
            }
    }
    @MainActor
    static func captureDisplayImage(
        _ option: DisplayCaptureOption,
        excluding blocked: AppDenylist = .none
    ) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )

        // Resolve the display again in case the monitor configuration changed.
        guard
            let display = content.displays.first(where: {
                $0.displayID == option.id
            })
        else {
            throw CaptureError.noDisplay
        }

        let filter = SCContentFilter(
            display: display,
            excludingWindows: windowsToHide(in: content, blocked: blocked)
        )

        let configuration = SCStreamConfiguration()
        let size = outputPixelSize(of: filter)
        configuration.width = size.width
        configuration.height = size.height
        configuration.showsCursor = SettingsStore.shared.showsCursor

        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )

        return image
    }

    @MainActor
    static func captureDisplay(_ option: DisplayCaptureOption) async throws -> URL {
        try await waitForDelay()
        return try save(try await captureDisplayImage(option))
    }
    @MainActor
    static func captureDisplayThumbnail(
        _ option: DisplayCaptureOption
    ) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )

        let olloProcessID = ProcessInfo.processInfo.processIdentifier

        let olloWindows = content.windows.filter {
            $0.owningApplication?.processID == olloProcessID
        }

        guard
            let display = content.displays.first(where: {
                $0.displayID == option.id
            })
        else {
            throw CaptureError.noDisplay
        }

        let filter = SCContentFilter(
            display: display,
            excludingWindows: olloWindows
        )

        let configuration = SCStreamConfiguration()

        let maximumDimension = 480.0
        let scale = min(
            maximumDimension / Double(display.width),
            maximumDimension / Double(display.height),
            1.0
        )

        configuration.width = max(1, Int(Double(display.width) * scale))
        configuration.height = max(1, Int(Double(display.height) * scale))
        configuration.showsCursor = SettingsStore.shared.showsCursor

        return try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
    }

    /// Windows that must not appear in a display or region capture: Ollo's own, and
    /// any that belong to a blocked app.
    private static func windowsToHide(
        in content: SCShareableContent,
        blocked: AppDenylist
    ) -> [SCWindow] {
        let olloProcessID = ProcessInfo.processInfo.processIdentifier

        return content.windows.filter { window in
            guard let app = window.owningApplication else { return false }

            return app.processID == olloProcessID
                || blocked.isBlocked(appName: app.applicationName, bundleID: app.bundleIdentifier)
        }
    }

    /// `SCDisplay.width/height` and `SCWindow.frame` are in points, but
    /// `SCStreamConfiguration.width/height` are pixels. Sizing from points
    /// yields half-resolution output on Retina displays, so the size comes from
    /// the filter's point-to-pixel scale and the quality chosen in Settings.
    private static func outputPixelSize(
        of filter: SCContentFilter
    ) -> (width: Int, height: Int) {
        SettingsStore.shared.captureQuality.outputSize(
            points: filter.contentRect.size,
            scale: Double(filter.pointPixelScale)
        )
    }

    static func save(_ image: CGImage) throws -> URL {
        let config = AppConfig.shared
        let fileManager = FileManager.default
        let directory = StorageLocation.directory()
        let format = SettingsStore.shared.imageFormat

        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw CaptureError.saveFailed
        }

        let formatter = DateFormatter()
        formatter.dateFormat = config.storage.timestampFormat

        let timestamp = formatter.string(from: Date())
        let uniqueSuffix = UUID().uuidString.prefix(8)

        let fileName =
            "\(config.storage.fileNamePrefix)-\(timestamp)-\(uniqueSuffix).\(format.fileExtension)"
        let destinationURL = directory.appendingPathComponent(fileName)

        guard format.write(image, to: destinationURL) else {
            throw CaptureError.saveFailed
        }

        return destinationURL
    }

    enum CaptureError: LocalizedError {
        case noDisplay
        case saveFailed
        case invalidRegion
        case noLastRegion

        var errorDescription: String? {
            switch self {
            case .invalidRegion:
                return AppConfig.shared.capture.invalidRegionMessage
            case .noLastRegion:
                return "Select an area once first, then this repeats it."
            case .noDisplay:
                return AppConfig.shared.capture.noDisplayMessage
            case .saveFailed:
                return AppConfig.shared.capture.saveFailureMessage
            }
        }
    }
}
