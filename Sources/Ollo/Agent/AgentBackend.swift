// Sources/Ollo/Agent/AgentBackend.swift
import AppKit
import CoreGraphics
import Foundation

/// What the agent service needs from the system. Faked in tests.
protocol AgentBackend: Sendable {
    func displays() async throws -> [DisplayInfo]
    func windows() async throws -> [WindowInfo]
    func captureWindow(id: UInt32) async throws -> CGImage
    /// `id == nil` means the main display. Windows of blocked apps are left out.
    func captureDisplay(id: UInt32?, excluding blocked: AppDenylist) async throws -> CGImage
    /// `rect` is in points, relative to the display, top-left origin. Windows of blocked
    /// apps are left out.
    func captureRegion(
        displayID: UInt32?,
        rect: CGRect,
        excluding blocked: AppDenylist
    ) async throws -> CGImage
    func store(_ image: CGImage) throws -> URL
}

struct LiveAgentBackend: AgentBackend {
    func displays() async throws -> [DisplayInfo] {
        let options = try await ScreenshotService.availableDisplays()
        let scales = await MainActor.run {
            Dictionary(
                uniqueKeysWithValues: NSScreen.screens.compactMap { screen -> (UInt32, Double)? in
                    guard
                        let id = screen.deviceDescription[
                            NSDeviceDescriptionKey("NSScreenNumber")
                        ] as? CGDirectDisplayID
                    else {
                        return nil
                    }

                    return (id, Double(screen.backingScaleFactor))
                }
            )
        }

        return options.map { option in
            DisplayInfo(
                id: option.id,
                isMain: option.isMainDisplay,
                isBuiltIn: option.isBuiltIn,
                width: option.display.width,
                height: option.display.height,
                scale: scales[option.id] ?? 1
            )
        }
    }

    func windows() async throws -> [WindowInfo] {
        try await ScreenshotService.availableWindows().map { option in
            let frame = option.window.frame

            return WindowInfo(
                id: option.window.windowID,
                app: option.applicationName,
                bundleId: option.window.owningApplication?.bundleIdentifier,
                title: option.window.title ?? "",
                isOnScreen: option.window.isOnScreen,
                frame: AgentFrame(
                    x: frame.minX, y: frame.minY, width: frame.width, height: frame.height
                )
            )
        }
    }

    func captureWindow(id: UInt32) async throws -> CGImage {
        let options = try await ScreenshotService.availableWindows()

        guard let option = options.first(where: { $0.window.windowID == id }) else {
            throw AgentError(.notFound, "Window \(id) is no longer available.")
        }

        return try await ScreenshotService.captureWindowImage(option)
    }

    func captureDisplay(id: UInt32?, excluding blocked: AppDenylist) async throws -> CGImage {
        guard let id else {
            return try await ScreenshotService.captureMainDisplayImage(excluding: blocked)
        }

        let options = try await ScreenshotService.availableDisplays()

        guard let option = options.first(where: { $0.id == id }) else {
            throw AgentError(.notFound, "Display \(id) was not found.")
        }

        return try await ScreenshotService.captureDisplayImage(option, excluding: blocked)
    }

    func captureRegion(
        displayID: UInt32?,
        rect: CGRect,
        excluding blocked: AppDenylist
    ) async throws -> CGImage {
        try await ScreenshotService.captureRegionImage(
            displayID: displayID ?? CGMainDisplayID(),
            rect: rect,
            excluding: blocked
        )
    }

    func store(_ image: CGImage) throws -> URL {
        try ScreenshotService.save(image)
    }
}
