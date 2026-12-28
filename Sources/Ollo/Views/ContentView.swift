// Sources/Ollo/Views/ContentView.swift

import AppKit
import SwiftUI

private struct DemoCapture: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let symbol: String
}

struct ContentView: View {
    @State private var searchQuery = ""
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
    @FocusState private var focusedAction: CaptureAction?
    @FocusState private var searchFocused: Bool

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    private let demoCaptures = [
        DemoCapture(
            title: "Login page",
            subtitle: "Today · Example capture",
            symbol: "rectangle.inset.filled"
        ),
        DemoCapture(
            title: "Dashboard",
            subtitle: "Today · Example capture",
            symbol: "chart.bar.xaxis"
        ),
        DemoCapture(
            title: "Research notes",
            subtitle: "Yesterday · Example capture",
            symbol: "doc.text"
        ),
    ]

    private var filteredActions: [CaptureAction] {
        guard !searchQuery.isEmpty else { return CaptureAction.allCases }

        return CaptureAction.allCases.filter {
            $0.title.localizedCaseInsensitiveContains(searchQuery)
                || $0.subtitle.localizedCaseInsensitiveContains(searchQuery)
        }
    }

    // MARK: - Body
    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.bottom, 24)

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
                    .onAppear(perform: focusSearch)
            }

            Spacer(minLength: 20)
            footer
        }
        .padding(28)
        .background(Color(red: 0.075, green: 0.078, blue: 0.095))
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onMoveCommand(perform: moveSelection)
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
                moveSelection(.left)
            case AppConfig.shared.controls.directionRight:
                moveSelection(.right)
            case AppConfig.shared.controls.directionUp:
                moveSelection(.up)
            case AppConfig.shared.controls.directionDown:
                moveSelection(.down)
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

            guard !showingLibrary,
                !showingSettings,
                filteredActions.contains(selectedAction)
            else {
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

            copyModeEnabled.toggle()

            let settings = AppConfig.shared.copyMode
            GeneralUtils.generateToast(
                title: copyModeEnabled
                    ? settings.enabledLabel
                    : settings.disabledLabel,
                message: copyModeEnabled
                    ? settings.enabledMessage
                    : settings.disabledMessage,
                thumbnailUrl: nil,
                type: GeneralUtils.INFO_TOAST_TYPE
            )
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloOpenScreenshotsLibrary)
        ) { notification in
            print(
                "Ollo (ContentView.swift): notifcation for olloOpenScreenshotsLibrary")
            withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                showingLibrary = true
                searchQuery = ""
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloLauncherShown)
        ) { _ in
            // The launcher can be reopened on any screen; typing should always search.
            if !showingLibrary && !showingSettings && !showingWindowPicker && !showingDisplayPicker {
                focusSearch()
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
        .onChange(of: searchQuery) { _, _ in
            let actions = filteredActions

            if !actions.contains(selectedAction), let first = actions.first {
                selectedAction = first
            }
        }
        .onKeyPress(.return) {
            guard !showingLibrary,
                !showingSettings,
                !showingWindowPicker,
                !showingDisplayPicker,
                filteredActions.contains(selectedAction)
            else {
                return .ignored
            }

            perform(selectedAction)
            return .handled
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

    private var launcherView: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.white.opacity(0.42))

                TextField("Search capture actions…", text: $searchQuery)
                    .focused($searchFocused)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
            }
            .padding(14)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .stroke(.white.opacity(0.07), lineWidth: 1)
            }

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(filteredActions) { action in
                    CaptureActionCard(
                        action: action,
                        isSelected: selectedAction == action,
                        onSelect: {
                            selectedAction = action
                            perform(action)
                        }
                    )
                    .focused($focusedAction, equals: action)
                    .keyboardShortcut(
                        KeyEquivalent(Character(action.shortcut)),
                        modifiers: []
                    )
                    .onHover { hovering in
                        if hovering {
                            withAnimation(.easeOut(duration: 0.12)) {
                                selectedAction = action
                            }
                        }
                    }
                }
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: searchQuery)
        }
    }

    private var settingsView: some View {
        SettingsView(isEditing: $settingsEditing, showingActivity: $showingActivity)
            .onDisappear { showingActivity = false }
            .transition(.opacity.combined(with: .move(edge: .trailing)))
    }

    private var libraryView: some View {
        ScreenshotLibraryView(isEditing: $libraryEditing)
            .transition(.opacity.combined(with: .move(edge: .trailing)))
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
        .transition(.opacity.combined(with: .move(edge: .trailing)))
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
        .transition(.opacity.combined(with: .move(edge: .trailing)))
    }

    // MARK: - Header
    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.62, green: 0.57, blue: 1.0),
                                Color(red: 0.37, green: 0.36, blue: 0.91),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Image(systemName: "viewfinder")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 3) {
                Text("ollo")
                    .font(.system(size: 25, weight: .bold, design: .rounded))

                Text(
                    showingLibrary
                        ? "Your capture library"
                        : showingSettings ? "Settings" : "Capture something worth keeping"
                )
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.52))
            }

            Spacer()

            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                    showingLibrary = false
                    showingSettings.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: showingSettings ? "arrow.left" : "gearshape")
                        .font(.system(size: 11, weight: .medium))

                    if !showingSettings {
                        Text(AppConfig.shared.settings.openHint)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                    }
                }
                .foregroundStyle(.white.opacity(0.42))
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .help(showingSettings ? "Back to capture actions" : "Settings")

            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                    showingSettings = false
                    showingLibrary.toggle()
                    searchQuery = ""
                }
            } label: {
                HStack(spacing: 8) {  // Explicitly groups and spaces the elements
                    Image(systemName: showingLibrary ? "arrow.left" : "clock.arrow.circlepath")
                        .font(.system(size: 11, weight: .medium))

                    if !showingLibrary {
                        Text("⌘ R")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                    }
                }
                .foregroundStyle(.white.opacity(0.42))
                .padding(.horizontal, 12)  // Adds breathing room inside the shared container
                .frame(height: 38)  // Keeps a consistent touch target height
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))  // Applies background to the entire HStack
            }
            .buttonStyle(.plain)
            .help(showingLibrary ? "Back to capture actions" : "Recent captures")
        }
    }

    // MARK: - Footer
    private var footer: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color(red: 0.43, green: 0.83, blue: 0.62))
                .frame(width: 6, height: 6)

            Text("OLLO PROTOTYPE")
                .tracking(1.2)
                .padding(.vertical, 9)

            Spacer()

            if !showingLibrary && !showingSettings {
                Button {
                    copyModeEnabled.toggle()

                    let settings = AppConfig.shared.copyMode
                    GeneralUtils.generateToast(
                        title: copyModeEnabled
                            ? settings.enabledLabel
                            : settings.disabledLabel,
                        message: copyModeEnabled
                            ? settings.enabledMessage
                            : settings.disabledMessage,
                        thumbnailUrl: nil,
                        type: GeneralUtils.INFO_TOAST_TYPE
                    )
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.on.clipboard")

                        Text(copyModeEnabled ? "Copy Mode On " : "Copy Mode Off")
                            .font(.system(size: 11, design: .monospaced))

                        Text("⌘ C")
                            .font(.system(size: 9, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        copyModeEnabled
                            ? Color(red: 0.24, green: 0.32, blue: 0.27)
                            : Color.white.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(
                                copyModeEnabled
                                    ? Color.green.opacity(0.4)
                                    : Color.white.opacity(0.08),
                                lineWidth: 1
                            )
                    }
                }
                .buttonStyle(.plain)

                Text("↑ ↓ Navigate")
                Text("↵ Select")
                Text("esc Close")
            }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.white.opacity(0.48))
    }

    // MARK: - local helpers

    private func moveSelection(_ direction: MoveCommandDirection) {
        let actions = filteredActions
        guard !actions.isEmpty, !showingLibrary, !showingSettings else { return }

        let currentIndex = actions.firstIndex(of: selectedAction) ?? 0
        let columns = 2
        var nextIndex = currentIndex

        switch direction {
        case .left:
            nextIndex = currentIndex == 0 ? actions.count - 1 : currentIndex - 1
        case .right:
            nextIndex = (currentIndex + 1) % actions.count
        case .up:
            nextIndex =
                currentIndex >= columns
                ? currentIndex - columns
                : min(actions.count - 1, currentIndex + columns)
        case .down:
            nextIndex =
                currentIndex + columns < actions.count
                ? currentIndex + columns
                : currentIndex % columns
        @unknown default:
            break
        }

        withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
            selectedAction = actions[nextIndex]
            focusedAction = actions[nextIndex]
        }
    }

    /// A launcher should always be ready to type into. The field is rebuilt whenever the
    /// home screen comes back (from Settings, the library, a picker), so ask for focus again.
    private func focusSearch() {
        DispatchQueue.main.async {
            searchFocused = true
        }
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
                searchQuery = ""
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

        if !showingLibrary && !showingWindowPicker && searchQuery.count > 0 {
            searchQuery = String(searchQuery.dropLast())
        } else if searchQuery.count == 0 {
            // maybe close ollo at this point?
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
