import AppKit
import SwiftUI

private struct DemoCapture: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let symbol: String
}

struct ContentView: View {
    @State private var query = ""
    @State private var showingLibrary = false
    @State private var showingNotice = false
    @State private var noticeTitle = ""
    @State private var noticeMessage = ""
    @State private var selectedAction: CaptureAction = .window
    @State private var showingWindowPicker = false
    @FocusState private var focusedAction: CaptureAction?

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
        guard !query.isEmpty else { return CaptureAction.allCases }

        return CaptureAction.allCases.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.subtitle.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.bottom, 24)

            if showingLibrary {
                libraryView
            } else {
                launcherView
            }

            Spacer(minLength: 20)
            footer
        }
        .padding(28)
        .background(Color(red: 0.075, green: 0.078, blue: 0.095))
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onMoveCommand(perform: moveSelection)
        .alert(noticeTitle, isPresented: $showingNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(noticeMessage)
        }
        .sheet(isPresented: $showingWindowPicker) {
            WindowPickerView(
                onCaptured: { savedURL in
                    showingWindowPicker = false

                    noticeTitle = AppConfig.shared.capture.successTitle
                    noticeMessage = """
                        \(AppConfig.shared.capture.successMessage)

                        \(savedURL.path)
                        """
                    showingNotice = true
                },
                onCancel: {
                    showingWindowPicker = false
                }
            )
        }
    }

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

                Text(showingLibrary ? "Your capture library" : "Capture something worth keeping")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.52))
            }

            Spacer()

            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                    showingLibrary.toggle()
                    query = ""
                }
            } label: {
                Image(systemName: showingLibrary ? "arrow.left" : "clock.arrow.circlepath")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 38, height: 38)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .help(showingLibrary ? "Back to capture actions" : "Recent captures")
        }
    }

    private var launcherView: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.white.opacity(0.42))

                TextField("Search capture actions…", text: $query)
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
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: query)
        }
    }

    private func actionCard(_ action: CaptureAction) -> some View {
        let isSelected = selectedAction == action

        return Button {
            selectedAction = action
            perform(action)
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: action.symbol)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(
                            isSelected
                                ? Color(red: 0.72, green: 0.70, blue: 1.0)
                                : .white.opacity(0.82)
                        )

                    Spacer()

                    Text(action.shortcut)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.38))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 6))
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(action.title)
                        .font(.system(size: 15, weight: .semibold))

                    Text(action.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.48))
                        .lineLimit(1)
                }

                HStack {
                    Text(isSelected ? "Selected" : "Capture")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(
                            isSelected
                                ? Color(red: 0.75, green: 0.73, blue: 1.0)
                                : .white.opacity(0.32)
                        )

                    Spacer()

                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(isSelected ? 0.75 : 0.25))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 16)
                    .fill(
                        isSelected
                            ? Color(red: 0.17, green: 0.16, blue: 0.27)
                            : Color.white.opacity(0.035)
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(
                        isSelected
                            ? Color(red: 0.52, green: 0.47, blue: 0.95).opacity(0.9)
                            : Color.white.opacity(0.07),
                        lineWidth: 1
                    )
            }
            .scaleEffect(isSelected ? 1.0 : 0.99)
        }
        .buttonStyle(.plain)
        .focused($focusedAction, equals: action)
        .keyboardShortcut(KeyEquivalent(Character(action.shortcut)), modifiers: [])
        .onHover { hovering in
            if hovering {
                withAnimation(.easeOut(duration: 0.12)) {
                    selectedAction = action
                }
            }
        }
        .accessibilityLabel("\(action.title). \(action.subtitle)")
    }

    private var libraryView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("RECENT")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.6)
                    .foregroundStyle(.white.opacity(0.42))

                Spacer()

                Text("Demo content")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.35))
            }

            ForEach(demoCaptures) { capture in
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(.white.opacity(0.06))
                        .frame(width: 56, height: 48)
                        .overlay {
                            Image(systemName: capture.symbol)
                                .font(.system(size: 18))
                                .foregroundStyle(.white.opacity(0.68))
                        }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(capture.title)
                            .font(.system(size: 13, weight: .medium))

                        Text(capture.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.42))
                    }

                    Spacer()

                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.35))
                }
                .padding(10)
                .background(.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 12))
            }

            Text("These are placeholders. Real screenshots and persistent storage come next.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.42))
                .padding(.top, 3)
        }
        .transition(.opacity.combined(with: .move(edge: .trailing)))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color(red: 0.43, green: 0.83, blue: 0.62))
                .frame(width: 6, height: 6)

            Text("OLLO PROTOTYPE")
                .tracking(1.2)

            Spacer()

            if !showingLibrary {
                Text("↑ ↓ Navigate")
                Text("↵ Select")
                Text("esc Close")
            } else {
                Text("⌘ V  Copy image — coming soon")
            }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.white.opacity(0.38))
    }

    private func moveSelection(_ direction: MoveCommandDirection) {
        let actions = filteredActions
        guard !actions.isEmpty, !showingLibrary else { return }

        let currentIndex = actions.firstIndex(of: selectedAction) ?? 0
        var nextIndex = currentIndex

        switch direction {
        case .left:
            nextIndex = max(0, currentIndex - 1)
        case .right:
            nextIndex = min(actions.count - 1, currentIndex + 1)
        case .up:
            nextIndex = max(0, currentIndex - 2)
        case .down:
            nextIndex = min(actions.count - 1, currentIndex + 2)
        @unknown default:
            break
        }

        withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
            selectedAction = actions[nextIndex]
            focusedAction = actions[nextIndex]
        }
    }

    private func perform(_ action: CaptureAction) {
        selectedAction = action

        switch action {
        case .window:
            showingWindowPicker = true

        case .currentScreen:
            Task { @MainActor in
                do {
                    let savedURL =
                        try await ScreenshotService.captureMainDisplay()

                    noticeTitle = AppConfig.shared.capture.successTitle
                    noticeMessage = """
                        \(AppConfig.shared.capture.successMessage)

                        \(savedURL.path)
                        """
                } catch {
                    noticeTitle = AppConfig.shared.capture.failureTitle
                    noticeMessage = error.localizedDescription
                }

                showingNotice = true
            }

        case .otherScreen, .region:
            noticeTitle = AppConfig.shared.capture.failureTitle
            noticeMessage = "This capture mode has not been implemented yet."
            showingNotice = true
        }
    }

}
