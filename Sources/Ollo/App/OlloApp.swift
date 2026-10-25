// Sources/Ollo/App/OlloApp.swift
import AppKit
import SwiftUI

@main
struct OlloApp: App {
    @NSApplicationDelegateAdaptor(OlloAppDelegate.self)
    private var appDelegate

    var body: some Scene {
        WindowGroup("Ollo") {
            ContentView()
                .background(WindowAccessor())
                .frame(minWidth: 680, minHeight: 560)
                .onAppear {
                    DispatchQueue.main.async {
                        print("Ollo: ContentView appeared; hiding launcher window if present")
                        guard
                            let window = NSApp.windows.first(where: {
                                $0.title == "Ollo"
                            })
                        else {
                            print("Ollo: No launcher window found")
                            return
                        }
                        print("Ollo: Hiding launcher window on appear")
                        window.orderOut(nil)
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 760, height: 620)
    }
}

@MainActor
final class OlloAppDelegate: NSObject, NSApplicationDelegate {
    private let shortcutService = GlobalShortcutService()

    private var outsideClickMonitor: Any?
    private var navigationKeyMonitor: Any?
    private var escapeHotKeyID: UInt32?
    private var copyModeHotKeyID: UInt32?
    private var isShowingOllo = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        print("Ollo: applicationDidFinishLaunching called")
        NSApp.setActivationPolicy(.regular)

        let shortcuts = AppConfig.shared.shortcuts

        _ = shortcutService.register(
            key: shortcuts.showOlloKey,
            modifiers: shortcuts.showOlloModifiers
        ) {
            self.toggleOllo()
        }

        _ = shortcutService.register(
            key: shortcuts.captureScreenKey,
            modifiers: shortcuts.modifierKeys
        ) {
            NotificationCenter.default.post(
                name: .olloCaptureMainScreen,
                object: nil
            )
        }

        print("Ollo: App launched; waiting for SwiftUI window.")
    }

    private func installNavigationKeyMonitor() {
        guard navigationKeyMonitor == nil else { return }

        navigationKeyMonitor = NSEvent.addLocalMonitorForEvents(
            matching: .keyDown
        ) { event in
            let isOlloKeyWindow = NSApp.keyWindow?.title == "Ollo"
            print(
                "Ollo: key=\(event.keyCode), " + "isOlloKeyWindow=\(isOlloKeyWindow)"
            )

            guard isOlloKeyWindow else {
                return event
            }

            let direction: String

            switch event.keyCode {
            case 123: direction = "left"
            case 124: direction = "right"
            case 125: direction = "down"
            case 126: direction = "up"
            case 36, 76:
                NotificationCenter.default.post(
                    name: .olloConfirmSelection,
                    object: nil
                )
                return nil
            default:
                return event
            }

            print("Ollo: Posting navigation: \(direction)")

            NotificationCenter.default.post(
                name: .olloNavigateSelection,
                object: direction
            )

            return nil
        }
    }

    private func toggleOllo() {
        guard
            let window = NSApp.windows.first(where: {
                $0.title == "Ollo"
            })
        else {
            print("Ollo: No launcher window found")
            return
        }

        if window.isVisible {
            print("Ollo: Hiding launcher")
            dismissOllo()
        } else {
            print("Ollo: Showing launcher")
            showOllo(window)
        }
    }

    private func showOllo(_ window: NSWindow) {
        guard !isShowingOllo else { return }

        isShowingOllo = true

        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        window.makeKeyAndOrderFront(nil)
        window.makeMain()

        installNavigationKeyMonitor()
        installOutsideClickMonitor()
        print("Ollo: Showing Ollo window and installing shortcuts")
        if escapeHotKeyID == nil {
            escapeHotKeyID = shortcutService.register(
                key: "escape",
                modifiers: []
            ) { [weak self] in
                self?.dismissOllo()
            }
        }

        if copyModeHotKeyID == nil {
            let copyMode = AppConfig.shared.copyMode

            copyModeHotKeyID = shortcutService.register(
                key: copyMode.shortcutKey,
                modifiers: copyMode.shortcutModifiers
            ) {
                NotificationCenter.default.post(
                    name: .olloToggleCopyMode,
                    object: nil
                )
            }
        }
        print("Ollo: Show Ollo complete")
    }

    func dismissOllo() {
        guard isShowingOllo else { return }

        isShowingOllo = false
        removeOutsideClickMonitor()
        if let id = escapeHotKeyID {
            shortcutService.unregister(id: id)
            escapeHotKeyID = nil
        }

        if let id = copyModeHotKeyID {
            shortcutService.unregister(id: id)
            copyModeHotKeyID = nil
        }
        if let window = NSApp.windows.first(where: {
            $0.title == "Ollo"
        }) {
            window.orderOut(nil)
        }

        print("Ollo: Dismissing Ollo window and unregistering shortcuts complete")
    }

    private func installOutsideClickMonitor() {
        guard outsideClickMonitor == nil else { return }

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            let clickLocation = NSEvent.mouseLocation

            Task { @MainActor in
                guard
                    let self,
                    let window = NSApp.windows.first(where: {
                        $0.title == "Ollo" && $0.isVisible
                    })
                else {
                    return
                }

                let frame = window.frame

                if frame.contains(clickLocation) {
                    return
                }

                self.dismissOllo()
            }
        }
    }

    private func removeOutsideClickMonitor() {
        guard let monitor = outsideClickMonitor else { return }

        NSEvent.removeMonitor(monitor)
        outsideClickMonitor = nil
    }

}

extension Notification.Name {
    static let olloCaptureMainScreen =
        Notification.Name("ollo.captureMainScreen")

    static let olloNavigateSelection =
        Notification.Name("ollo.navigateSelection")

    static let olloConfirmSelection =
        Notification.Name("ollo.confirmSelection")

    static let olloToggleCopyMode =
        Notification.Name("ollo.toggleCopyMode")
}
