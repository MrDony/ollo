// Sources/Ollo/Views/ContentView.swift

import AppKit
import SwiftUI

struct ContentView: View {
    @State private var showingLibrary = false
    @State private var showingSettings = false
    @State private var libraryEditing = false
    @State private var settingsEditing = false
    @State private var showingActivity = false
    @State private var toast: ToastPayload?
    @State private var selectedAction: CaptureAction = .window
    @State private var showingWindowPicker = false
    @State private var showingDisplayPicker = false
    @State private var copyModeEnabled = SettingsStore.shared.copyModeEnabled

    /// The screen on show, in the same order of precedence as `page`.
    private var scene: WaveScene {
        if showingLibrary { return .library }
        if showingSettings { return showingActivity ? .activity : .settings }
        if showingWindowPicker { return .windows }
        if showingDisplayPicker { return .displays }
        return .home
    }

    private var place: RailView.Place {
        switch scene {
        case .library: .library
        case .settings, .activity: .settings
        case .home, .windows, .displays: .capture
        }
    }

    // MARK: - Body
    var body: some View {
        HStack(spacing: 10) {
            RailView(place: place, go: go)

            page
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .glassPanel()
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { GradientWave() }
        .ignoresSafeArea()
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .animation(Theme.motion, value: scene)
        .onChange(of: scene) { _, scene in
            WaveState.shared.show(scene)
            NotificationCenter.default.post(name: .olloSceneChanged, object: scene)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloNavigateSelection)
        ) { notification in
            guard let direction = notification.object as? String else {
                return
            }
            print(
                "Ollo (ContentView.swift): notifcation for olloNavigateSelection direction:\(direction)"
            )
            if direction == AppConfig.shared.controls.directionBack {
                goBackIfRequired()
                return
            }

            // The wave rolls along with the selection, on every screen.
            let forward = direction == AppConfig.shared.controls.directionDown
                || direction == AppConfig.shared.controls.directionRight
            WaveState.shared.nudge(forward ? 1 : -1)

            // Subviews handle their own arrow-key navigation.
            guard !showingWindowPicker,
                !showingDisplayPicker,
                !showingLibrary,
                !showingSettings
            else {
                return
            }

            switch direction {
            case AppConfig.shared.controls.directionLeft,
                AppConfig.shared.controls.directionUp:
                moveSelection(-1)
            case AppConfig.shared.controls.directionRight,
                AppConfig.shared.controls.directionDown:
                moveSelection(1)
            default:
                break
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloConfirmSelection)
        ) { _ in
            if showingWindowPicker {
                // Return confirms the selected window.
                // The picker is responsible for capturing it.
                NotificationCenter.default.post(
                    name: .olloCaptureSelectedWindow,
                    object: nil
                )
                return
            }
            if showingDisplayPicker {
                NotificationCenter.default.post(
                    name: .olloCaptureSelectedDisplay,
                    object: nil
                )
                return
            }

            guard !showingLibrary, !showingSettings else {
                return
            }

            perform(selectedAction)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloCommandCPressed)
        ) { _ in
            if showingLibrary {
                NotificationCenter.default.post(
                    name: .olloCopySelectedScreenshot,
                    object: nil
                )
                return
            }

            guard !showingWindowPicker, !showingDisplayPicker, !showingSettings else { return }

            toggleCopyMode()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloOpenScreenshotsLibrary)
        ) { notification in
            print(
                "Ollo (ContentView.swift): notifcation for olloOpenScreenshotsLibrary")
            withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                showingLibrary = true
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloOpenSettings)
        ) { _ in
            withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                showingLibrary = false
                showingSettings = true
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloEscapePressed)
        ) { _ in
            print(
                "Ollo (ContentView.swift): notifcation for olloEscapePressed")
            // Escape first ends typing in Settings, and only then leaves it.
            if showingSettings && showingActivity {
                showingActivity = false
            } else if showingSettings && settingsEditing {
                settingsEditing = false
            } else if showingLibrary && libraryEditing {
                libraryEditing = false
            } else if showingWindowPicker || showingDisplayPicker || showingLibrary || showingSettings {
                goBackIfRequired()
            } else {
                NotificationCenter.default.post(
                    name: .olloDismissRequested,
                    object: nil
                )
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloToastMessage),
            perform: handleToastMessage
        )
        .onReceive(
            NotificationCenter.default.publisher(for: .olloRegionSelected)
        ) { notification in
            guard let selection = notification.object as? RegionSelection else {
                return
            }

            captureRegion(selection)
        }
        // Escape is handled by the global Escape hotkey (see OlloAppDelegate), which is active
        // whenever the launcher is shown. A second handler here would hide the whole app
        // on top of that, for example when Escape is pressed in a text field.
        .onChange(of: copyModeEnabled) { _, enabled in
            SettingsStore.shared.copyModeEnabled = enabled
        }
        .overlay(alignment: .top) {
            if let toast {
                ScreenshotToastView(
                    title: toast.title,
                    message: toast.message,
                    thumbnailUrl: toast.thumbnailUrl,
                    type: toast.type
                )
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .transition(
                    .move(edge: .top)
                        .combined(with: .opacity)
                )
                .zIndex(1)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: toast?.id)
        .task(id: toast?.id) {
            guard toast != nil else { return }

            try? await Task.sleep(nanoseconds: AppConfig.shared.ui.toastShownTime)

            guard !Task.isCancelled else { return }

            withAnimation {
                toast = nil
            }
        }

    }

    @ViewBuilder
    private var page: some View {
        if showingLibrary {
            libraryView
        } else if showingSettings {
            settingsView
        } else if showingWindowPicker {
            windowPickerView
        } else if showingDisplayPicker {
            displayPickerView
        } else {
            launcherView
        }
    }

    private var launcherView: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("Capture")
                    .font(.system(size: 17, weight: .semibold))
                Spacer()
                Text(SettingsStore.shared.shortcut(for: .openOllo).display)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)

            ForEach(CaptureAction.allCases) { action in
                CaptureActionRow(
                    action: action,
                    isSelected: selectedAction == action,
                    onSelect: { perform(action) }
                )
                .onHover { hovering in
                    if hovering { selectedAction = action }
                }
            }

            Spacer(minLength: 8)

            copyModeSwitch

            KeyHints(text: "↑↓ move   ↵ capture   esc close")
                .padding(.top, 8)
        }
        .transition(pageTransition)
        .onReceive(NotificationCenter.default.publisher(for: .olloPickAction)) { note in
            guard let action = note.object as? CaptureAction else { return }
            perform(action)
        }
    }

    private var copyModeSwitch: some View {
        Button(action: toggleCopyMode) {
            HStack(spacing: 12) {
                Image(systemName: "doc.on.clipboard")
                    .foregroundStyle(copyModeEnabled ? Theme.success : Theme.muted)

                Text("Copy Mode")
                    .font(.system(size: 13, weight: .medium))

                Spacer()

                KeyCap(key: "⌘C")

                Capsule()
                    .fill(copyModeEnabled ? Theme.accent : Theme.text.opacity(0.16))
                    .frame(width: 34, height: 20)
                    .overlay(alignment: copyModeEnabled ? .trailing : .leading) {
                        Circle()
                            .fill(.white)
                            .padding(2)
                    }
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.radius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(Theme.motion, value: copyModeEnabled)
        .accessibilityLabel("Copy Mode \(copyModeEnabled ? "on" : "off")")
    }

    private var pageTransition: AnyTransition {
        .opacity.combined(with: .offset(x: 24))
    }

    private var settingsView: some View {
        SettingsView(isEditing: $settingsEditing, showingActivity: $showingActivity)
            .onDisappear { showingActivity = false }
            .transition(pageTransition)
    }

    private var libraryView: some View {
        ScreenshotLibraryView(isEditing: $libraryEditing)
            .transition(pageTransition)
    }

    private var windowPickerView: some View {
        WindowPickerView(
            onCaptured: { savedURL in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.84)) {
                    showingWindowPicker = false
                }

                handleCapturedScreenshot(at: savedURL)
            },
            onCancel: {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.84)) {
                    showingWindowPicker = false
                }
            },
            onError: { message in
                showingWindowPicker = false
                GeneralUtils.generateToast(
                    title: AppConfig.shared.capture.failureTitle,
                    message: message,
                    thumbnailUrl: nil,
                    type: GeneralUtils.ERROR_TOAST_TYPE
                )
            }

        )
        .transition(pageTransition)
    }

    private var displayPickerView: some View {
        DisplayPickerView(
            onCaptured: { savedURL in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.84)) {
                    showingDisplayPicker = false
                }

                handleCapturedScreenshot(at: savedURL)
            },
            onCancel: {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.84)) {
                    showingDisplayPicker = false
                }
            },
            onError: { message in
                showingDisplayPicker = false

                GeneralUtils.generateToast(
                    title: AppConfig.shared.capture.failureTitle,
                    message: message,
                    thumbnailUrl: nil,
                    type: GeneralUtils.ERROR_TOAST_TYPE
                )
            }
        )
        .transition(pageTransition)
    }

    // MARK: - local helpers

    private func moveSelection(_ offset: Int) {
        let actions = CaptureAction.allCases
        guard scene == .home else { return }

        let index = actions.firstIndex(of: selectedAction) ?? 0

        withAnimation(Theme.motion) {
            selectedAction = actions[(index + offset + actions.count) % actions.count]
        }
    }

    private func go(_ place: RailView.Place) {
        withAnimation(Theme.motion) {
            settingsEditing = false
            libraryEditing = false
            showingActivity = false
            showingWindowPicker = false
            showingDisplayPicker = false
            showingLibrary = place == .library
            showingSettings = place == .settings
        }
    }

    private func toggleCopyMode() {
        copyModeEnabled.toggle()

        let settings = AppConfig.shared.copyMode
        GeneralUtils.generateToast(
            title: copyModeEnabled ? settings.enabledLabel : settings.disabledLabel,
            message: copyModeEnabled ? settings.enabledMessage : settings.disabledMessage,
            thumbnailUrl: nil,
            type: GeneralUtils.INFO_TOAST_TYPE
        )
    }

    private func goBackIfRequired() {
        print(
            "Ollo (ContentView.swift): goBackIfRequired called with showingWindowPicker:\(showingWindowPicker) showingLibrary:\(showingLibrary)"
        )

        if showingSettings && showingActivity {
            showingActivity = false
            return
        }
        if showingSettings {
            settingsEditing = false

            withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                showingSettings = false
            }
            return
        }
        if showingLibrary {
            libraryEditing = false
            withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                showingLibrary = false
            }
            return
        }
        if showingWindowPicker {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                showingWindowPicker = false
            }
            return
        }
        if showingDisplayPicker {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                showingDisplayPicker = false
            }
            return
        }
    }

    private func perform(_ action: CaptureAction) {
        print("Ollo (ContentView.swift): performing action \(action)")
        selectedAction = action

        switch action {
        case .window:
            withAnimation(.spring(response: 0.35, dampingFraction: 0.84)) {
                showingWindowPicker = true
            }

        case .currentScreen:
            Task { @MainActor in
                do {
                    let savedURL =
                        try await ScreenshotService.captureMainDisplay()

                    handleCapturedScreenshot(at: savedURL)
                } catch {
                    GeneralUtils.generateToast(
                        title: AppConfig.shared.capture.failureTitle,
                        message: error.localizedDescription,
                        thumbnailUrl: nil,
                        type: GeneralUtils.ERROR_TOAST_TYPE
                    )
                }
            }

        case .otherDisplays:
            withAnimation(.spring(response: 0.35, dampingFraction: 0.84)) {
                showingDisplayPicker = true
            }

        case .region:
            // The overlay lives outside SwiftUI; the app delegate owns it
            // because it also owns the panel and the Escape hotkey.
            NotificationCenter.default.post(
                name: .olloStartRegionSelection,
                object: nil
            )
        }
    }

    private func captureRegion(_ selection: RegionSelection) {
        Task { @MainActor in
            do {
                let savedURL = try await ScreenshotService.captureRegion(selection)

                handleCapturedScreenshot(at: savedURL)
            } catch {
                GeneralUtils.generateToast(
                    title: AppConfig.shared.capture.failureTitle,
                    message: error.localizedDescription,
                    thumbnailUrl: nil,
                    type: GeneralUtils.ERROR_TOAST_TYPE
                )
            }
        }
    }

    private func handleCapturedScreenshot(at url: URL) {
        CaptureFeedback.report(savedAt: url, copyMode: copyModeEnabled)
    }

    private func handleToastMessage(_ notification: Notification) {
        guard let payload = notification.object as? ToastPayload else {
            print("Ollo (ContentView.swift): error in casting toastData")

            return
        }
        withAnimation {
            toast = ToastPayload(
                title: payload.title,
                message: payload.message,
                thumbnailUrl: payload.thumbnailUrl,
                type: payload.type
            )
        }
    }
}
