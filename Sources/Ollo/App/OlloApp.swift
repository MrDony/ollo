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
            width: WaveScene.home.windowSize.width,
            height: WaveScene.home.windowSize.height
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
    private let statusItem = StatusItemController()
    private var globalHotKeyIDs: [ShortcutAction: UInt32] = [:]
    /// The shortcut whose new keys Settings is waiting for.
    private var recordingShortcut: ShortcutAction?
    /// The window size of the screen on show.
    private var panelSize = WaveScene.home.windowSize

    /// Never shown (Ollo has no menu bar of its own), but it is what makes ⌘X ⌘C ⌘V ⌘A
    /// and ⌘Z work in text fields.
    private func installEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let item = NSMenuItem()
        item.submenu = edit
        let menu = NSMenu()
        menu.addItem(item)
        NSApp.mainMenu = menu
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Flush the log line by line, so it is live when output goes to a file.
        setvbuf(stdout, nil, _IOLBF, 0)

        print("Ollo (OlloApp.swift): applicationDidFinishLaunching called")

        NSApp.setActivationPolicy(.accessory)
        createOlloPanel()
        installEditMenu()

        _ = registerGlobalHotKeys()
        configureStatusItem()
        observeShortcutSettings()

        NotificationCenter.default.addObserver(
            forName: .olloDismissRequested,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.dismissOllo()
            }
        }

        // Another app is about to take over, so focus is not handed back.
        NotificationCenter.default.addObserver(
            forName: .olloLeaveForOtherApp, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.dismissOllo(restoreFocus: false)
            }
        }

        NotificationCenter.default.addObserver(
            forName: .olloOpenEditor, object: nil, queue: .main
        ) { [weak self] note in
            guard let url = note.object as? URL else { return }
            MainActor.assumeIsolated {
                if let previous = self?.previousApp {
                    EditorWindowController.shared.returnTo = previous
                }
                self?.dismissOllo(restoreFocus: false)
                EditorWindowController.shared.open(url: url)
            }
        }

        NotificationCenter.default.addObserver(
            forName: .olloReturnToLibrary, object: nil, queue: nil
        ) { [weak self] note in
            let previous = note.object as? NSRunningApplication
            MainActor.assumeIsolated {
                self?.showLauncher(then: .olloOpenScreenshotsLibrary)
                // Dismissing the library goes back to the app that was in use before.
                if let previous { self?.previousApp = previous }
            }
        }

        NotificationCenter.default.addObserver(
            forName: .olloSceneChanged, object: nil, queue: .main
        ) { [weak self] note in
            guard let scene = note.object as? WaveScene else { return }
            MainActor.assumeIsolated {
                self?.resizePanel(to: scene.windowSize)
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

        NotificationCenter.default.addObserver(forName: .olloHideToast, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.toastHUD.hide() }
        }

        _ = SharedScreenshot.shared
        startAgentServer()

        print("Ollo (OlloApp.swift): App launched; panel created and hidden.")
    }

    func applicationWillTerminate(_ notification: Notification) {
        agentServer?.stop()
        // Also clears a copy left behind by a crash.
        SharedScreenshot.shared.remove()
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
            audit: FileAuditLog(),
            sharedScreenshot: { SharedScreenshot.shared.current() }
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

    // MARK: - Shortcuts

    /// False if macOS refused one of them.
    private func registerGlobalHotKeys() -> Bool {
        unregisterGlobalHotKeys()

        for action in ShortcutAction.allCases {
            globalHotKeyIDs[action] = shortcutService.register(
                SettingsStore.shared.shortcut(for: action)
            ) { [weak self] in
                switch action {
                case .openOllo: self?.toggleOllo()
                case .captureScreen: self?.captureMainScreen()
                case .repeatArea: self?.repeatLastArea()
                }
            }
        }

        return globalHotKeyIDs.count == ShortcutAction.allCases.count
    }

    private func unregisterGlobalHotKeys() {
        globalHotKeyIDs.values.forEach { shortcutService.unregister(id: $0) }
        globalHotKeyIDs = [:]
    }

    private func observeShortcutSettings() {
        let center = NotificationCenter.default

        center.addObserver(forName: .olloRecordShortcut, object: nil, queue: .main) {
            [weak self] note in
            let action = (note.object as? String).flatMap(ShortcutAction.init(rawValue:))
            MainActor.assumeIsolated {
                guard let self else { return }

                if let action {
                    self.beginRecording(action)
                } else {
                    self.endRecording()
                }
            }
        }

        center.addObserver(forName: .olloShortcutsChanged, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated {
                _ = self?.registerGlobalHotKeys()
            }
        }

        center.addObserver(forName: .olloMenuBarSettingChanged, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated {
                self?.statusItem.setVisible(SettingsStore.shared.showsMenuBarIcon)
            }
        }
    }

    /// Every hotkey is released while recording, so the pressed keys reach Settings
    /// instead of running a command.
    private func beginRecording(_ action: ShortcutAction) {
        guard isShowingOllo else { return }

        recordingShortcut = action
        unregisterGlobalHotKeys()
        unregisterEscapeHotKey()
        unregisterCopyModeHotKey()
    }

    private func endRecording(refused: Bool = false) {
        guard recordingShortcut != nil else { return }

        recordingShortcut = nil
        _ = registerGlobalHotKeys()
        registerEscapeHotKey()
        registerCopyModeHotKey()

        NotificationCenter.default.post(
            name: .olloShortcutRecordingEnded, object: refused ? "refused" : nil)
    }

    private func record(_ event: NSEvent) {
        guard let action = recordingShortcut else { return }

        if event.keyCode == 53 {  // Escape
            endRecording()
            return
        }

        let keyCode = UInt32(event.keyCode)
        let flags = event.modifierFlags
        var modifiers: Shortcut.Modifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }

        guard
            let key = Shortcut.namedKeys[keyCode]
                ?? event.characters(byApplyingModifiers: [])?.uppercased(),
            !key.isEmpty
        else { return }

        let shortcut = Shortcut(keyCode: keyCode, modifiers: modifiers, key: key)
        let store = SettingsStore.shared

        if let problem = store.problem(with: shortcut, for: action) {
            // Keep waiting for a usable combination.
            NotificationCenter.default.post(name: .olloShortcutRejected, object: problem)
            return
        }

        let previous = store.shortcut(for: action)
        store.setShortcut(shortcut, for: action)

        if registerGlobalHotKeys() {
            endRecording()
        } else {
            store.setShortcut(previous, for: action)
            endRecording(refused: true)
        }
    }

    // MARK: - Menu bar

    private func configureStatusItem() {
        statusItem.open = { [weak self] in self?.showLauncher(then: nil) }
        statusItem.openLibrary = { [weak self] in
            self?.showLauncher(then: .olloOpenScreenshotsLibrary)
        }
        statusItem.openSettings = { [weak self] in
            self?.showLauncher(then: .olloOpenSettings)
        }
        statusItem.repeatArea = { [weak self] in
            self?.dismissOllo()
            self?.repeatLastArea()
        }
        statusItem.capture = { [weak self] in
            self?.dismissOllo()
            self?.captureMainScreen()
        }
        statusItem.setVisible(SettingsStore.shared.showsMenuBarIcon)
    }

    private func showLauncher(then page: Notification.Name?) {
        guard let panel = olloPanel else { return }

        showOllo(panel)

        if let page {
            NotificationCenter.default.post(name: page, object: nil)
        }
    }

    // MARK: - Global capture shortcut

    /// Capture the main display, whether or not the launcher is open.
    private func captureMainScreen() {
        Task { @MainActor in
            do {
                let url = try await ScreenshotService.captureMainDisplay()
                CaptureFeedback.report(savedAt: url, copyMode: SettingsStore.shared.copyModeEnabled)
            } catch is CancellationError {
            } catch {
                CaptureFeedback.reportFailure(error)
            }
        }
    }

    private func repeatLastArea() {
        Task { @MainActor in
            do {
                let url = try await ScreenshotService.captureLastRegion()
                CaptureFeedback.report(savedAt: url, copyMode: SettingsStore.shared.copyModeEnabled)
            } catch is CancellationError {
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

    private func registerCopyModeHotKey() {
        guard copyModeHotKeyID == nil else { return }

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

    private func unregisterCopyModeHotKey() {
        guard let id = copyModeHotKeyID else { return }

        shortcutService.unregister(id: id)
        copyModeHotKeyID = nil
    }

    private func createOlloPanel() {

        let panel = OlloPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [
                .titled,
                .fullSizeContentView,
            ],
            backing: .buffered,
            defer: false
        )

        panel.title = "Ollo"
        // Clear, so that the backdrop decides how much shows through.
        panel.isOpaque = false
        panel.backgroundColor = .clear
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

        let host = NSHostingController(rootView: ContentView())
        // The window's size follows the screen on show, not SwiftUI's idea of it.
        host.sizingOptions = []
        panel.contentViewController = host

        panel.setContentSize(panelSize)
        panel.orderOut(nil)

        olloPanel = panel

        print("Ollo (OlloApp.swift): Fixed-size, centered NSPanel created.")

    }

    private func installNavigationKeyMonitor() {
        guard navigationKeyMonitor == nil else { return }

        navigationKeyMonitor = NSEvent.addLocalMonitorForEvents(
            matching: .keyDown
        ) { [weak self] event in
            let isOlloKeyWindow = NSApp.keyWindow?.title == "Ollo"

            print(
                "Ollo (OlloApp.swift): key=\(event.keyCode), "
                    + "isOlloKeyWindow=\(isOlloKeyWindow)"
            )

            guard isOlloKeyWindow else {
                return event
            }

            // Local monitors run on the main thread.
            let recorded = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.recordingShortcut != nil else { return false }
                self.record(event)
                return true
            }

            if recorded { return nil }

            // 1–4 pick a launcher card, unless something is being typed.
            if event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
                !(NSApp.keyWindow?.firstResponder is NSTextView),
                let digit = event.charactersIgnoringModifiers,
                let action = CaptureAction.allCases.first(where: { $0.shortcut == digit })
            {
                NotificationCenter.default.post(name: .olloPickAction, object: action)
                return nil
            }

            let direction: String

            switch event.keyCode {
            case 123: direction = AppConfig.shared.controls.directionLeft
            case 124: direction = AppConfig.shared.controls.directionRight
            case 125: direction = AppConfig.shared.controls.directionDown
            case 126: direction = AppConfig.shared.controls.directionUp

            // Tab steps between the side bar and the page, from anywhere.
            case 48 where !(NSApp.keyWindow?.firstResponder is NSTextView):
                NotificationCenter.default.post(name: .olloToggleRail, object: nil)
                return nil

            case 2 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(name: .olloToggleDelay, object: nil)
                return nil
            case 36 where event.modifierFlags.contains(.command):
                NotificationCenter.default.post(name: .olloSendSelectedScreenshot, object: nil)
                return nil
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

    /// Middle of the screen the pointer is on: that is where the user is working.
    private func center(_ panel: NSPanel) {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main

        guard let screen else { return }

        panel.setFrameOrigin(
            DisplayGeometry.centeredOrigin(for: panel.frame.size, in: screen.frame))
    }

    /// Grows or shrinks around the window's own middle, staying on its screen.
    private func resizePanel(to size: CGSize) {
        panelSize = size

        guard let panel = olloPanel else { return }

        let old = panel.frame
        var frame = NSRect(
            x: (old.midX - size.width / 2).rounded(), y: (old.midY - size.height / 2).rounded(),
            width: size.width, height: size.height)

        if let visible = panel.screen?.visibleFrame {
            frame.origin.x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
            frame.origin.y = max(visible.minY, min(frame.minY, visible.maxY - frame.height))
        }

        guard panel.isVisible else {
            panel.setFrame(frame, display: false)
            return
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration =
                NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.26
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(frame, display: true)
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

        // Restore the designed dimensions and center on every opening.
        panel.setContentSize(panelSize)
        center(panel)
        WaveState.shared.isRunning = true
        NotificationCenter.default.post(name: .olloLauncherShown, object: nil)

        // Shown before activating: activating with no window here makes macOS leave
        // a full-screen app for the desktop.
        panel.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)

        installNavigationKeyMonitor()
        installOutsideClickMonitor()

        print("Ollo (OlloApp.swift): Panel shown; registering temporary shortcuts.")

        registerEscapeHotKey()

        registerCopyModeHotKey()

        print("Ollo (OlloApp.swift): Show complete.")
    }

    /// `restoreFocus` is false when the user clicked another app to dismiss the launcher:
    /// that click has already chosen where focus goes.
    func dismissOllo(restoreFocus: Bool = true) {
        guard isShowingOllo else { return }

        isShowingOllo = false
        endRecording()
        removeOutsideClickMonitor()
        regionSelection.cancel()
        unregisterEscapeHotKey()

        unregisterCopyModeHotKey()

        olloPanel?.orderOut(nil)
        WaveState.shared.isRunning = false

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

    static let olloFocusRail = Notification.Name("olloFocusRail")
    static let olloToggleRail = Notification.Name("olloToggleRail")
    static let olloLauncherShown = Notification.Name("olloLauncherShown")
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

    static let olloReturnToLibrary = Notification.Name("ollo.returnToLibrary")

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

    static let olloSendSelectedScreenshot =
        Notification.Name("ollo.sendSelectedScreenshot")

    static let olloToggleDelay =
        Notification.Name("ollo.toggleDelay")

    static let olloHideToast =
        Notification.Name("ollo.hideToast")

    static let olloToastMessage =
        Notification.Name("ollo.toastMessage")

    static let olloStartRegionSelection =
        Notification.Name("ollo.startRegionSelection")

    static let olloOpenSettings =
        Notification.Name("ollo.openSettings")

    /// Object: a `ShortcutAction` raw value to start recording, nil to stop.
    static let olloRecordShortcut =
        Notification.Name("ollo.recordShortcut")

    static let olloShortcutRejected =
        Notification.Name("ollo.shortcutRejected")

    static let olloShortcutRecordingEnded =
        Notification.Name("ollo.shortcutRecordingEnded")

    static let olloShortcutsChanged =
        Notification.Name("ollo.shortcutsChanged")

    static let olloMenuBarSettingChanged =
        Notification.Name("ollo.menuBarSettingChanged")

    static let olloLeaveForOtherApp =
        Notification.Name("ollo.leaveForOtherApp")

    static let olloPickAction =
        Notification.Name("ollo.pickAction")

    /// Object: the `WaveScene` now on show.
    static let olloSceneChanged =
        Notification.Name("ollo.sceneChanged")

    static let olloRegionSelected =
        Notification.Name("ollo.regionSelected")
}
