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
    /// The app that was frontmost when the launcher opened, so focus can go back to it.
    private var previousApp: NSRunningApplication?
    private let regionSelection = RegionSelectionController()
    private let toastHUD = ToastHUDController()
    private var agentServer: AgentServer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Flush the log line by line, so it is live when output goes to a file.
        setvbuf(stdout, nil, _IOLBF, 0)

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
            self.captureMainScreen()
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

        NotificationCenter.default.addObserver(
            forName: .olloOpenEditor, object: nil, queue: .main
        ) { [weak self] note in
            guard let url = note.object as? URL else { return }
            MainActor.assumeIsolated {
                self?.dismissOllo(restoreFocus: false)
                EditorWindowController.shared.open(url: url)
            }
        }

        NotificationCenter.default.addObserver(
            forName: .olloStartRegionSelection,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.beginRegionSelection()
            }
        }

        // While the launcher is closed, show toasts in their own small window.
        NotificationCenter.default.addObserver(
            forName: .olloToastMessage,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let payload = notification.object as? ToastPayload else { return }

            Task { @MainActor in
                guard let self, !self.isShowingOllo else { return }
                self.toastHUD.show(payload)
            }
        }

        startAgentServer()

        print("Ollo (OlloApp.swift): App launched; panel created and hidden.")
    }

    func applicationWillTerminate(_ notification: Notification) {
        agentServer?.stop()
    }

    // MARK: - Agent interface

    private func startAgentServer() {
        let service = AgentService(
            backend: LiveAgentBackend(),
            consent: ConsentCoordinator.shared,
            identify: { peer, reportedName in
                ClientIdentity.resolve(
                    ancestors: ProcessAncestry.ancestors(of: peer.pid),
                    reportedName: reportedName
                )
            },
            didCapture: { url, description, client in
                let strings = AppConfig.shared.agent

                Task { @MainActor in
                    GeneralUtils.generateToast(
                        title: strings.captureToastTitle,
                        message: String(
                            format: strings.captureToastMessage,
                            client.displayName,
                            description
                        ),
                        thumbnailUrl: url,
                        type: GeneralUtils.INFO_TOAST_TYPE
                    )
                }
            },
            blocked: { AppDenylist.current() },
            audit: FileAuditLog()
        )

        let server = AgentServer(path: AgentSocket.defaultPath) { request, peer in
            await service.process(request, peer: peer)
        }

        do {
            try server.start()
            agentServer = server
            print("Ollo (OlloApp.swift): agent socket listening at \(AgentSocket.defaultPath)")
        } catch {
            print("Ollo (OlloApp.swift): agent socket not started: \(error)")
        }
    }

    // MARK: - Global capture shortcut

    /// ⌘⇧1: capture the main display, whether or not the launcher is open.
    private func captureMainScreen() {
        Task { @MainActor in
            do {
                let url = try await ScreenshotService.captureMainDisplay()
                CaptureFeedback.report(savedAt: url, copyMode: SettingsStore.shared.copyModeEnabled)
            } catch {
                CaptureFeedback.reportFailure(error)
            }
        }
    }

    // MARK: - Region selection

    private func beginRegionSelection() {
        guard
            isShowingOllo,
            !regionSelection.isActive,
            let panel = olloPanel
        else {
            return
        }

        // Region capture stays on the display that contains Ollo.
        let screens = NSScreen.screens
        let index = DisplayGeometry.indexOfDisplay(
            mostOverlapping: panel.frame,
            in: screens.map(\.frame)
        )

        guard let screen = index.map({ screens[$0] }) ?? panel.screen ?? NSScreen.main
        else {
            print("Ollo (OlloApp.swift): No display found for region selection.")
            return
        }

        // The Carbon Escape hotkey would otherwise dismiss Ollo instead of
        // cancelling the selection.
        unregisterEscapeHotKey()

        regionSelection.begin(on: screen) { [weak self] selection in
            self?.endRegionSelection(selection)
        }
    }

    /// `selection` is nil when the user cancelled.
    private func endRegionSelection(_ selection: RegionSelection?) {
        guard isShowingOllo else { return }

        registerEscapeHotKey()
        olloPanel?.makeKeyAndOrderFront(nil)

        guard let selection else { return }

        // ContentView owns the shared save, Copy Mode and toast handling.
        NotificationCenter.default.post(
            name: .olloRegionSelected,
            object: selection
        )
    }

    private func registerEscapeHotKey() {
        guard escapeHotKeyID == nil else { return }

        escapeHotKeyID = shortcutService.register(
            key: "escape",
            modifiers: []
        ) {
            NotificationCenter.default.post(name: .olloEscapePressed, object: nil)
        }
    }

    private func unregisterEscapeHotKey() {
        guard let id = escapeHotKeyID else { return }

        shortcutService.unregister(id: id)
        escapeHotKeyID = nil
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
            case 51 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(
                    name: .olloTrashSelectedScreenshot, object: nil)
                return nil
            case 45 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(
                    name: .olloRenameSelectedScreenshot, object: nil)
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
            case 17 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(name: .olloCopySelectedText, object: nil)
                return nil
            // ⌘= / ⌘- / ⌘0 zoom the library preview.
            case 24 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(name: .olloZoomPreview, object: 1)
                return nil
            case 27 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(name: .olloZoomPreview, object: -1)
                return nil
            case 29 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(name: .olloZoomPreview, object: 0)
                return nil
            case 14 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(
                    name: .olloEditSelectedScreenshot,
                    object: nil
                )
                return nil
            case 15 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(
                    name: .olloOpenScreenshotsLibrary,
                    object: nil
                )
                return nil
            case 1, 43:  // S and comma
                // Plain "s" or "," must reach text fields.
                guard event.modifierFlags.contains(.command) else {
                    return event
                }

                NotificationCenter.default.post(
                    name: .olloOpenSettings,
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

        let frontmost = NSWorkspace.shared.frontmostApplication
        previousApp = frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            ? nil : frontmost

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

        NotificationCenter.default.post(name: .olloLauncherShown, object: nil)

        print("Ollo (OlloApp.swift): Panel shown; registering temporary shortcuts.")

        registerEscapeHotKey()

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

    /// `restoreFocus` is false when the user clicked another app to dismiss the launcher:
    /// that click has already chosen where focus goes.
    func dismissOllo(restoreFocus: Bool = true) {
        guard isShowingOllo else { return }

        isShowingOllo = false
        removeOutsideClickMonitor()
        regionSelection.cancel()
        unregisterEscapeHotKey()

        if let id = copyModeHotKeyID {
            shortcutService.unregister(id: id)
            copyModeHotKeyID = nil
        }

        olloPanel?.orderOut(nil)

        if restoreFocus {
            previousApp?.activate()
        }

        previousApp = nil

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

                // Clicks on the region selection overlay are not "outside" the launcher,
                // even though macOS sometimes reports them to this global monitor.
                if self.regionSelection.isActive {
                    return
                }

                if panel.frame.contains(clickLocation) {
                    return
                }

                self.dismissOllo(restoreFocus: false)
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

    static let olloEditSelectedScreenshot =
        Notification.Name("ollo.editSelectedScreenshot")

    static let olloScreenshotSaved =
        Notification.Name("ollo.screenshotSaved")

    static let olloTrashSelectedScreenshot =
        Notification.Name("ollo.trashSelectedScreenshot")

    static let olloRenameSelectedScreenshot =
        Notification.Name("ollo.renameSelectedScreenshot")

    static let olloCopySelectedText =
        Notification.Name("ollo.copySelectedText")

    static let olloZoomPreview =
        Notification.Name("ollo.zoomPreview")

    static let olloOpenEditor =
        Notification.Name("ollo.openEditor")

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

    static let olloStartRegionSelection =
        Notification.Name("ollo.startRegionSelection")

    static let olloLauncherShown =
        Notification.Name("ollo.launcherShown")

    static let olloOpenSettings =
        Notification.Name("ollo.openSettings")

    static let olloRegionSelected =
        Notification.Name("ollo.regionSelected")
}
