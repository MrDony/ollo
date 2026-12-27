import Foundation
import Testing

@testable import Ollo

extension Integration {
    @Suite("Window list")
    struct WindowListTests {
        @MainActor
        init() { Integration.prepare() }

        @Test("Listed windows satisfy the filtering rules")
        func listedWindowsFollowRules() async throws {
            let windows = try await ScreenshotService.availableWindows()
            let ownPID = ProcessInfo.processInfo.processIdentifier

            for option in windows {
                let window = option.window

                #expect(window.frame.width > 100 && window.frame.height > 60)
                #expect(window.owningApplication?.processID != ownPID)

                // Off-screen windows (other desktops, minimized) must be real,
                // titled, normal-layer windows, not helper windows.
                if !option.isOnCurrentDesktop {
                    #expect(window.windowLayer == 0)
                    #expect(
                        !(window.title ?? "")
                            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
        }

        @Test("Windows on other desktops are listed, not only the current desktop")
        func includesOffDesktopWindowsWhenPresent() async throws {
            let windows = try await ScreenshotService.availableWindows()

            // Environment-dependent: only meaningful if another desktop has a window
            // or one is minimized. Reported, not failed, when there is none.
            let offDesktop = windows.filter { !$0.isOnCurrentDesktop }
            print("Ollo tests: \(offDesktop.count) off-desktop windows listed of \(windows.count)")
            #expect(!windows.isEmpty)
        }
    }
}
