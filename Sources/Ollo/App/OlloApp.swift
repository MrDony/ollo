// Sources/Ollo/App/OlloApp.swift
import AppKit
import SwiftUI

@main
struct OlloApp: App {
    @NSApplicationDelegateAdaptor(OlloAppDelegate.self)
    private var appDelegate

    var body: some Scene {
        WindowGroup("Ollo") {
            EmptyView()
                .onAppear {
                    DispatchQueue.main.async {
                        guard
                            let window = NSApp.windows.first(where: {
                                $0.title == "Ollo"
                            })
                        else {
                            return
                        }

                        window.orderOut(nil)
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(
            width: CGFloat(AppConfig.shared.window.minWidth),
            height: CGFloat(AppConfig.shared.window.minHeight)
        )
    }
}

@MainActor
final class OlloAppDelegate: NSObject, NSApplicationDelegate {
    private let shortcutService = GlobalShortcutService()

    private var olloPanel: OlloPanel?
    private var outsideClickMonitor: Any?
    private var navigationKeyMonitor: Any?
    private var escapeHotKeyID: UInt32?
    private var copyModeHotKeyID: UInt32?
    private var isShowingOllo = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        print("Ollo (OlloApp.swift): applicationDidFinishLaunching called")

        NSApp.setActivationPolicy(.accessory)
        createOlloPanel()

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

        NotificationCenter.default.addObserver(
            forName: .olloDismissRequested,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.dismissOllo()
            }
        }

        print("Ollo (OlloApp.swift): App launched; panel created and hidden.")
    }

    private func createOlloPanel() {

        let panel = OlloPanel(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: AppConfig.shared.window.minWidth,
                height: AppConfig.shared.window.minHeight
            ),
            styleMask: [
                .titled,
                .fullSizeContentView,
            ],
            backing: .buffered,
            defer: false
        )

        panel.title = "Ollo"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false

        // Hide all standard macOS window controls.
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true

        panel.level = .floating
        panel.collectionBehavior = [
            .fullScreenAuxiliary,
            .canJoinAllSpaces,
        ]

        panel.contentViewController = NSHostingController(
            rootView: ContentView()
        )

        panel.setContentSize(
            NSSize(
                width: AppConfig.shared.window.minWidth, height: AppConfig.shared.window.minHeight))
        panel.center()
        panel.orderOut(nil)

        olloPanel = panel

        print("Ollo (OlloApp.swift): Fixed-size, centered NSPanel created.")

    }

    private func installNavigationKeyMonitor() {
        guard navigationKeyMonitor == nil else { return }

        navigationKeyMonitor = NSEvent.addLocalMonitorForEvents(
            matching: .keyDown
        ) { event in
            let isOlloKeyWindow = NSApp.keyWindow?.title == "Ollo"

            print(
                "Ollo (OlloApp.swift): key=\(event.keyCode), "
                    + "isOlloKeyWindow=\(isOlloKeyWindow)"
            )

            guard isOlloKeyWindow else {
                return event
            }

            let direction: String

            switch event.keyCode {
            case 123: direction = AppConfig.shared.controls.directionLeft
            case 124: direction = AppConfig.shared.controls.directionRight
            case 125: direction = AppConfig.shared.controls.directionDown
            case 126: direction = AppConfig.shared.controls.directionUp

            case 36, 76:
                NotificationCenter.default.post(
                    name: .olloConfirmSelection,
                    object: nil
                )
                return nil
            case 51:
                if let firstResponder = NSApp.keyWindow?.firstResponder,
                    firstResponder is NSTextView || firstResponder is NSTextField
                {
                    return event
                }
                // backspace pressed. pull out of library view
                direction = AppConfig.shared.controls.directionBack

            case 31 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(
                    name: .olloOpenSelectedScreenshot,
                    object: nil
                )
                return nil
            case 15 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(
                    name: .olloOpenScreenshotsLibrary,
                    object: nil
                )
                return nil
            case 3 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(
                    name: .olloFocusLibrarySearch,
                    object: nil
                )
                return nil

            default:
                return event
            }

            NotificationCenter.default.post(
                name: .olloNavigateSelection,
                object: direction
            )

            return nil
        }
    }

    private func toggleOllo() {
        guard let panel = olloPanel else {
            print("Ollo (OlloApp.swift): Panel not found")
            return
        }

        if isShowingOllo {
            print("Ollo (OlloApp.swift): Hiding launcher")
            dismissOllo()
        } else {
            print("Ollo (OlloApp.swift): Showing launcher")
            showOllo(panel)
        }
    }

    private func showOllo(_ panel: OlloPanel) {
        guard !isShowingOllo else { return }

        isShowingOllo = true

        panel.level = .floating
        panel.collectionBehavior = [
            .fullScreenAuxiliary,
            .canJoinAllSpaces,
        ]

        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)

        // Restore the designed dimensions and center on every opening.
        panel.setContentSize(
            NSSize(
                width: AppConfig.shared.window.minWidth, height: AppConfig.shared.window.minHeight))
        panel.center()

        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()

        installNavigationKeyMonitor()
        installOutsideClickMonitor()

        print("Ollo (OlloApp.swift): Panel shown; registering temporary shortcuts.")

        if escapeHotKeyID == nil {
            escapeHotKeyID = shortcutService.register(
                key: "escape",
                modifiers: []
            ) {
                NotificationCenter.default.post(name: .olloEscapePressed, object: nil)
            }
        }

        if copyModeHotKeyID == nil {
            let copyMode = AppConfig.shared.copyMode

            copyModeHotKeyID = shortcutService.register(
                key: copyMode.shortcutKey,
                modifiers: copyMode.shortcutModifiers
            ) {
                NotificationCenter.default.post(
                    name: .olloCommandCPressed,
                    object: nil
                )
            }
        }

        print("Ollo (OlloApp.swift): Show complete.")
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

        olloPanel?.orderOut(nil)

        print("Ollo (OlloApp.swift): Panel hidden; temporary shortcuts unregistered.")
    }

    private func installOutsideClickMonitor() {
        guard outsideClickMonitor == nil else { return }

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [
                .leftMouseDown,
                .rightMouseDown,
                .otherMouseDown,
            ]
        ) { [weak self] _ in
            let clickLocation = NSEvent.mouseLocation

            Task { @MainActor in
                guard
                    let self,
                    let panel = self.olloPanel,
                    panel.isVisible
                else {
                    return
                }

                if panel.frame.contains(clickLocation) {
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

    static let olloCaptureSelectedDisplay =
        Notification.Name("olloCaptureSelectedDisplay")

    static let olloNavigateSelection =
        Notification.Name("ollo.navigateSelection")

    static let olloConfirmSelection =
        Notification.Name("ollo.confirmSelection")

    static let olloCommandCPressed =
        Notification.Name("ollo.commandCPressed")

    static let olloCopySelectedScreenshot =
        Notification.Name("ollo.copySelectedScreenshot")

    static let olloOpenSelectedScreenshot =
        Notification.Name("ollo.openSelectedScreenshot")

    static let olloOpenScreenshotsLibrary =
        Notification.Name("ollo.openScreenshotsLibrary")

    static let olloFocusLibrarySearch =
        Notification.Name("ollo.focusLibrarySearch")

    static let olloEscapePressed =
        Notification.Name("olloEscapePressed")

    static let olloDismissRequested =
        Notification.Name("olloDismissRequested")

    static let olloCaptureSelectedWindow =
        Notification.Name("ollo.captureSelectedWindow")

    static let olloToastMessage =
        Notification.Name("ollo.toastMessage")
}
