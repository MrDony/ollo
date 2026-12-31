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
    @State private var delayEnabled = SettingsStore.shared.delayEnabled
    /// The arrow keys are in one of two places: the page, or the side bar.
    @State private var inRail = false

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
            RailView(place: place, isFocused: inRail) { target in
                inRail = false
                go(target)
            }

            page
                .environment(\.railFocused, inRail)
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .glassPanel()
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { GradientWave(seeThrough: true) }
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
                inRail = false
                goBackIfRequired()
                return
            }

            if inRail {
                navigateRail(direction)
                return
            }

            // Subviews handle their own arrow-key navigation.
            guard !showingWindowPicker,
                !showingDisplayPicker,
                !showingLibrary,
                !showingSettings
            else {
                return
            }

            switch direction {
            case AppConfig.shared.controls.directionLeft:
                inRail = true
            case AppConfig.shared.controls.directionUp:
                moveSelection(-1)
            case AppConfig.shared.controls.directionDown:
                moveSelection(1)
            default:
                break
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloConfirmSelection)
        ) { _ in
            if inRail {
                inRail = false
                return
            }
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
        .modifier(RailFocusRequests(inRail: $inRail))
        .modifier(DelayToggle(isOn: $delayEnabled, isShown: scene == .home))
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
            inRail = false
            go(.library)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloOpenSettings)
        ) { _ in
            inRail = false
            go(.settings)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloEscapePressed)
        ) { _ in
            print(
                "Ollo (ContentView.swift): notifcation for olloEscapePressed")
            // Escape first leaves the side bar, then ends typing, and only then the page.
            if inRail {
                inRail = false
            } else if showingSettings && showingActivity {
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
            ScreenTitle(
                title: "What to capture",
                detail: SettingsStore.shared.shortcut(for: .openOllo).display
            )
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

            HStack(spacing: 8) {
                copyModeSwitch
                delaySwitch
            }

            KeyHints(text: "↑↓ move   ↵ capture   ← side bar   esc close")
                .padding(.top, 8)
        }
        .transition(pageTransition)
        .onReceive(NotificationCenter.default.publisher(for: .olloPickAction)) { note in
            guard let action = note.object as? CaptureAction else { return }
            inRail = false
            perform(action)
        }
    }

    private var copyModeSwitch: some View {
        optionSwitch(
            "Copy Mode", symbol: "doc.on.clipboard", key: "⌘C", isOn: copyModeEnabled,
            action: toggleCopyMode)
    }

    private var delaySwitch: some View {
        optionSwitch(
            "\(CaptureDelay.seconds)s delay", symbol: "timer", key: "⌘D", isOn: delayEnabled
        ) { delayEnabled.toggle() }
    }

    private func optionSwitch(
        _ title: String, symbol: String, key: String, isOn: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .foregroundStyle(isOn ? Theme.focus : Theme.muted)

                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)

                Spacer(minLength: 4)

                KeyCap(key: key)

                Capsule()
                    .fill(isOn ? Theme.accent : Theme.text.opacity(0.16))
                    .frame(width: 34, height: 20)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle()
                            .fill(.white)
                            .padding(2)
                    }
            }
            .padding(.horizontal, 16)
            .frame(height: 42)
            .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(Theme.motion, value: isOn)
        .accessibilityLabel("\(title) \(isOn ? "on" : "off")")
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

    /// ↑↓ walk the side bar, showing each place as they go; → goes into the page.
    private func navigateRail(_ direction: String) {
        let controls = AppConfig.shared.controls
        let places = RailView.Place.allCases
        let index = places.firstIndex(of: place) ?? 0

        switch direction {
        case controls.directionUp where index > 0:
            go(places[index - 1])
        case controls.directionDown where index < places.count - 1:
            go(places[index + 1])
        case controls.directionRight:
            inRail = false
        default:
            break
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
                } catch is CancellationError {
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
            } catch is CancellationError {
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

/// ⌘D on the home page, and remembering the choice.
private struct DelayToggle: ViewModifier {
    @Binding var isOn: Bool
    let isShown: Bool

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .olloToggleDelay)) { _ in
                if isShown { isOn.toggle() }
            }
            .onChange(of: isOn) { _, enabled in SettingsStore.shared.delayEnabled = enabled }
    }
}

/// The ways into and out of the side bar that come from elsewhere.
private struct RailFocusRequests: ViewModifier {
    @Binding var inRail: Bool

    func body(content: Content) -> some View {
        content
            // A page asks for this when ← has nothing left to do there.
            .onReceive(NotificationCenter.default.publisher(for: .olloFocusRail)) { _ in
                inRail = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .olloToggleRail)) { _ in
                inRail.toggle()
            }
            .onReceive(NotificationCenter.default.publisher(for: .olloLauncherShown)) { _ in
                inRail = false
            }
    }
}
