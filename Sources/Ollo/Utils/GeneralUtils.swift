// ollo/Sources/Ollo/Utils/GeneralUtils.swift

import Foundation
import AppKit
import CoreGraphics

enum GeneralUtils {
    // Make the function static so you don't need to instantiate GeneralUtils()
    @MainActor
    static func dumpWindowDiagnostics(_ stage: String = "MANUAL")  {
        print("\n========== Ollo Diagnostics: \(stage) ==========")

        // Which application macOS considers frontmost
        if let app = NSWorkspace.shared.frontmostApplication {
            print(
                """
                Frontmost app:
                  Name: \(app.localizedName ?? "Unknown")
                  Bundle: \(app.bundleIdentifier ?? "Unknown")
                  PID: \(app.processIdentifier)
                """)
        } else {
            print("Frontmost app: unavailable")
        }

        print("Ollo active: \(NSApp.isActive)")

        // Displays and their coordinate boundaries
        for (index, screen) in NSScreen.screens.enumerated() {
            let screenNumber =
                screen.deviceDescription[
                    NSDeviceDescriptionKey("NSScreenNumber")
                ] ?? "Unknown"
            // do not print all screens. only the ones that are screenshotable

            print(
                """
                Display \(index):
                  Name: \(screen.localizedName)
                  ID: \(screenNumber)
                  Frame: \(screen.frame)
                  Visible frame: \(screen.visibleFrame)
                """)
        }

        // Windows currently reported as on-screen by WindowServer
        let windows =
            CGWindowListCopyWindowInfo(
                .optionOnScreenOnly,
                kCGNullWindowID
            ) as? [[String: Any]] ?? []

        print("On-screen windows: \(windows.count)")

        for (index, info) in windows.prefix(35).enumerated() {
            let owner = info[kCGWindowOwnerName as String] as? String ?? "Unknown"
            let title = info[kCGWindowName as String] as? String ?? "(untitled)"
            let pid = info[kCGWindowOwnerPID as String] ?? "?"
            let layer = info[kCGWindowLayer as String] ?? "?"
            let bounds = info[kCGWindowBounds as String] ?? "?"
            if owner == "Control Centre" || owner == "Dock" || owner == "Notification Centre" {
                continue
            }
            print(
                """
                Window \(index):
                  App: \(owner)
                  Title: \(title)
                  PID: \(pid)
                  Layer: \(layer)
                  Bounds: \(bounds)
                """)
        }

        if let window = NSApp.windows.first(where: { $0.title == "Ollo" }) {
            print(
                """
                Ollo window:
                  Visible: \(window.isVisible)
                  Key: \(window.isKeyWindow)
                  Main: \(window.isMainWindow)
                  Level: \(window.level.rawValue)
                  Collection behavior: \(window.collectionBehavior.rawValue)
                  Frame: \(window.frame)
                  Screen: \(String(describing: window.screen?.localizedName))
                """)
        }

        print("========== End Diagnostics ==========\n")
    }
}
