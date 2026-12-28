// Sources/Ollo/Views/SettingsView.swift
import AppKit
import SwiftUI

/// Settings, built to be driven from the keyboard: one list of rows, ↑↓ to move,
/// ←→ to change the quality, Return for the row's action.
struct SettingsView: View {
    /// True while a blocked app's name is being typed. The launcher uses it to make
    /// Escape end the typing before it leaves Settings.
    @Binding var isEditing: Bool
    /// The activity log is a page inside Settings; the launcher uses this to make
    /// Escape return here first.
    @Binding var showingActivity: Bool

    @State private var quality = SettingsStore.shared.captureQuality
    @State private var approvedPrograms = ConsentStore.shared.allowed
    @State private var extraBlocked = SettingsStore.shared.extraBlockedApps
    @State private var newBlockedApp = ""
    @State private var format = SettingsStore.shared.imageFormat
    @State private var showsCursor = SettingsStore.shared.showsCursor
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var showsMenuBarIcon = SettingsStore.shared.showsMenuBarIcon
    @State private var shortcuts = Self.currentShortcuts()
    @State private var recording: ShortcutAction?
    /// Why the last keys were not accepted, and for which shortcut.
    @State private var shortcutNote: (action: ShortcutAction, text: String)?
    @State private var folderPath = StorageLocation.directory().path
    @State private var focus: Row = .quality
    @FocusState private var fieldFocused: Bool

    private enum Row: Hashable {
        case quality
        case format
        case cursor
        case folder
        case shortcut(ShortcutAction)
        case login
        case menuBar
        case program(String)
        case blocked(String)
        case addBlocked
        case activityLog
    }

    private let accent = Color(red: 0.52, green: 0.47, blue: 0.95)

    private var config: SettingsPageSettings {
        AppConfig.shared.settings
    }

    private var rows: [Row] {
        [.quality, .format, .cursor, .folder]
            + ShortcutAction.allCases.map(Row.shortcut)
            + [.login, .menuBar]
            + approvedPrograms.map(Row.program)
            + extraBlocked.map(Row.blocked)
            + [.addBlocked, .activityLog]
    }

    // MARK: - Body

    var body: some View {
        Group {
            if showingActivity {
                ActivityLogView()
            } else {
                list
            }
        }
        .onChange(of: quality) { _, newValue in
            SettingsStore.shared.captureQuality = newValue
        }
        .onChange(of: format) { _, newValue in
            SettingsStore.shared.imageFormat = newValue
        }
        .onChange(of: showsCursor) { _, newValue in
            SettingsStore.shared.showsCursor = newValue
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloShortcutRejected)
        ) { notification in
            guard let action = recording, let problem = notification.object as? ShortcutProblem
            else { return }

            shortcutNote = (action, text(for: problem))
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloShortcutRecordingEnded)
        ) { notification in
            shortcutNote =
                notification.object == nil
                ? nil : recording.map { ($0, config.shortcutRefused) }
            recording = nil
            shortcuts = Self.currentShortcuts()
        }
        .onDisappear { stopRecording() }
        .onChange(of: isEditing) { _, editing in
            fieldFocused = editing

            if editing {
                focus = .addBlocked
            } else {
                newBlockedApp = ""
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloNavigateSelection)
        ) { notification in
            guard !isEditing, !showingActivity, let direction = notification.object as? String else { return }

            handleNavigation(direction)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloConfirmSelection)
        ) { _ in
            guard !showingActivity else { return }

            if isEditing {
                commitNewBlockedApp()
            } else {
                activate(focus)
            }
        }
    }

    private var list: some View {
        VStack(spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        section(config.captureHeading) {
                            qualityRow
                            formatRow
                            toggleRow(.cursor, label: config.cursorLabel, isOn: showsCursor)
                            folderRow
                        }

                        section(config.shortcutsHeading) {
                            ForEach(ShortcutAction.allCases, id: \.self) { action in
                                shortcutRow(action)
                            }
                        }

                        section(config.generalHeading) {
                            toggleRow(.login, label: config.loginLabel, isOn: launchAtLogin)
                            toggleRow(
                                .menuBar, label: config.menuBarLabel, isOn: showsMenuBarIcon)
                        }

                        section(config.aiAccessHeading) {
                            if approvedPrograms.isEmpty {
                                emptyNote(config.aiAccessEmpty)
                            }

                            ForEach(approvedPrograms, id: \.self) { program in
                                actionRow(
                                    .program(program),
                                    title: CodeIdentity.displayName(forKey: program),
                                    action: config.aiAccessRevoke
                                )
                                .help(program)
                            }
                        }

                        section(
                            config.blockedHeading,
                            detail: String(
                                format: config.blockedBuiltIn,
                                AppConfig.shared.agent.blockedApps.count
                            )
                        ) {
                            ForEach(extraBlocked, id: \.self) { entry in
                                actionRow(.blocked(entry), title: entry, action: config.blockedRemove)
                            }

                            addBlockedRow
                        }

                        section(config.auditHeading) {
                            actionRow(.activityLog, title: config.auditOpen, action: "")
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
                .onChange(of: focus) { _, row in
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(row)
                    }
                }
            }

            Text(config.keysHint)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.4))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Layout

    private func section<Content: View>(
        _ title: String,
        detail: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title.uppercased())
                    .tracking(1.1)

                if let detail {
                    Text(detail)
                        .foregroundStyle(.white.opacity(0.28))
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white.opacity(0.42))
            .padding(.leading, 4)

            content()
        }
    }

    private func emptyNote(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.35))
            .padding(.leading, 4)
    }

    /// The look shared by every row. The focused row is the one Return acts on.
    private func rowBox<Content: View>(
        _ row: Row,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isFocused = focus == row

        return HStack(spacing: 10) {
            content()
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isFocused ? Color(red: 0.17, green: 0.16, blue: 0.27) : Color.white.opacity(0.035),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(
                    isFocused ? accent.opacity(0.9) : Color.white.opacity(0.07),
                    lineWidth: 1
                )
        }
        .contentShape(Rectangle())
        .id(row)
        .onTapGesture {
            stopRecording()
            focus = row
            activate(row)
        }
    }

    private func actionRow(_ row: Row, title: String, action: String) -> some View {
        rowBox(row) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)

            Spacer(minLength: 8)

            if focus == row {
                Text(action.isEmpty ? "↵" : "↵ \(action)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(accent)
            }
        }
    }

    private var qualityRow: some View {
        rowBox(.quality) {
            Text(config.qualityLabel)
                .font(.system(size: 13, weight: .medium))

            Spacer(minLength: 8)

            Text(exampleSize(for: quality))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.white.opacity(0.4))

            HStack(spacing: 4) {
                ForEach(CaptureQuality.allCases) { option in
                    Button {
                        quality = option
                        focus = .quality
                    } label: {
                        Text(title(for: option))
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(
                                quality == option
                                    ? Color(red: 0.45, green: 0.42, blue: 0.93)
                                    : Color.white.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 7)
                            )
                            .foregroundStyle(quality == option ? .white : .white.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var formatRow: some View {
        rowBox(.format) {
            Text(config.formatLabel)
                .font(.system(size: 13, weight: .medium))

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                ForEach(ImageFormat.allCases) { option in
                    Button {
                        format = option
                        focus = .format
                    } label: {
                        chipLabel(option.fileExtension.uppercased(), selected: format == option)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func toggleRow(_ row: Row, label: String, isOn: Bool) -> some View {
        rowBox(row) {
            Text(label)
                .font(.system(size: 13, weight: .medium))

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                ForEach([false, true], id: \.self) { value in
                    Button {
                        focus = row
                        setToggle(row, value)
                    } label: {
                        chipLabel(value ? config.on : config.off, selected: isOn == value)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var folderRow: some View {
        rowBox(.folder) {
            Text(config.folderLabel)
                .font(.system(size: 13, weight: .medium))

            Spacer(minLength: 8)

            Text(StorageLocation.isCustom() ? displayPath(folderPath) : config.folderDefault)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
                .truncationMode(.head)

            if focus == .folder {
                Text("↵ \(config.folderChoose)" + (StorageLocation.isCustom() ? "   \(config.folderReset)" : ""))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(accent)
            }
        }
    }

    private func shortcutRow(_ action: ShortcutAction) -> some View {
        let row = Row.shortcut(action)

        return rowBox(row) {
            Text(
                action == .openOllo ? config.openShortcutLabel : config.captureShortcutLabel
            )
            .font(.system(size: 13, weight: .medium))

            Spacer(minLength: 8)

            if let note = shortcutNote, note.action == action {
                Text(note.text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.orange)
            } else if focus == row && recording == nil {
                Text(config.shortcutChange)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(accent)
            }

            chipLabel(
                recording == action
                    ? config.shortcutRecording
                    : (shortcuts[action] ?? action.defaultShortcut).display,
                selected: recording == action
            )
        }
    }

    private static func currentShortcuts() -> [ShortcutAction: Shortcut] {
        Dictionary(
            uniqueKeysWithValues: ShortcutAction.allCases.map {
                ($0, SettingsStore.shared.shortcut(for: $0))
            })
    }

    private func text(for problem: ShortcutProblem) -> String {
        switch problem {
        case .needsModifier: config.shortcutNeedsModifier
        case .alreadyUsed: config.shortcutAlreadyUsed
        }
    }

    private func stopRecording() {
        guard recording != nil else { return }

        NotificationCenter.default.post(name: .olloRecordShortcut, object: nil)
    }

    private func resetShortcut(_ action: ShortcutAction) {
        let store = SettingsStore.shared
        let shortcut = action.defaultShortcut

        if let problem = store.problem(with: shortcut, for: action) {
            shortcutNote = (action, text(for: problem))
            return
        }

        store.setShortcut(shortcut, for: action)
        shortcuts = Self.currentShortcuts()
        shortcutNote = nil
        NotificationCenter.default.post(name: .olloShortcutsChanged, object: nil)
    }

    private func chipLabel(_ text: String, selected: Bool) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(
                selected ? Color(red: 0.45, green: 0.42, blue: 0.93) : Color.white.opacity(0.06),
                in: RoundedRectangle(cornerRadius: 7)
            )
            .foregroundStyle(selected ? .white : .white.opacity(0.6))
    }

    private func displayPath(_ path: String) -> String {
        path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    private var addBlockedRow: some View {
        rowBox(.addBlocked) {
            if isEditing {
                TextField(config.blockedPlaceholder, text: $newBlockedApp)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($fieldFocused)
            } else {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))

                Text(config.blockedAddLabel)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))

                Spacer(minLength: 8)

                if focus == .addBlocked {
                    Text("↵")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(accent)
                }
            }
        }
    }

    // MARK: - Keyboard

    private func handleNavigation(_ direction: String) {
        let controls = AppConfig.shared.controls

        switch direction {
        case controls.directionUp:
            moveFocus(-1)

        case controls.directionDown:
            moveFocus(1)

        case controls.directionLeft:
            change(-1)

        case controls.directionRight:
            change(1)

        default:
            break
        }
    }

    private func moveFocus(_ offset: Int) {
        let all = rows

        guard let index = all.firstIndex(of: focus) else {
            focus = .quality
            return
        }

        focus = all[min(max(index + offset, 0), all.count - 1)]
        shortcutNote = nil
    }

    /// ← and → on the focused row.
    private func change(_ offset: Int) {
        switch focus {
        case .quality: changeQuality(offset)
        case .format: format = offset < 0 ? .png : .jpeg
        case .cursor: setToggle(.cursor, offset > 0)
        case .login: setToggle(.login, offset > 0)
        case .folder:
            if offset < 0 { resetFolder() }
        case .menuBar: setToggle(.menuBar, offset > 0)
        case .shortcut(let action):
            if offset < 0 { resetShortcut(action) }
        default: break
        }
    }

    private func setToggle(_ row: Row, _ value: Bool) {
        switch row {
        case .cursor:
            showsCursor = value
        case .login:
            LoginItem.set(value)
            launchAtLogin = LoginItem.isEnabled  // what the system actually says
        case .menuBar:
            showsMenuBarIcon = value
            SettingsStore.shared.showsMenuBarIcon = value
            NotificationCenter.default.post(name: .olloMenuBarSettingChanged, object: nil)
        default: break
        }
    }

    private func resetFolder() {
        SettingsStore.shared.screenshotFolder = nil
        folderPath = StorageLocation.directory().path
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = config.folderPrompt
        panel.directoryURL = StorageLocation.directory()

        if panel.runModal() == .OK, let url = panel.url {
            SettingsStore.shared.screenshotFolder = url.path
            folderPath = StorageLocation.directory().path
        }
    }

    private func changeQuality(_ offset: Int) {
        let all = CaptureQuality.allCases
        guard let index = all.firstIndex(of: quality) else { return }

        quality = all[min(max(index + offset, 0), all.count - 1)]
    }

    // MARK: - Actions

    private func activate(_ row: Row) {
        let index = rows.firstIndex(of: row) ?? 0

        switch row {
        case .quality, .format:
            return

        case .cursor:
            setToggle(.cursor, !showsCursor)
            return

        case .login:
            setToggle(.login, !launchAtLogin)
            return

        case .menuBar:
            setToggle(.menuBar, !showsMenuBarIcon)
            return

        case .shortcut(let action):
            shortcutNote = nil
            recording = action
            NotificationCenter.default.post(name: .olloRecordShortcut, object: action.rawValue)
            return

        case .folder:
            chooseFolder()
            return

        case .program(let program):
            ConsentStore.shared.revoke(program)
            approvedPrograms = ConsentStore.shared.allowed

        case .blocked(let entry):
            extraBlocked.removeAll { $0 == entry }
            SettingsStore.shared.extraBlockedApps = extraBlocked

        case .addBlocked:
            isEditing = true
            return

        case .activityLog:
            showingActivity = true
            return
        }

        // The removed row is gone; keep the focus where it was.
        let after = rows
        focus = after[min(index, after.count - 1)]
    }

    private func commitNewBlockedApp() {
        let entry = newBlockedApp.trimmingCharacters(in: .whitespacesAndNewlines)

        if !entry.isEmpty,
            !extraBlocked.contains(where: { $0.lowercased() == entry.lowercased() })
        {
            extraBlocked.append(entry)
            SettingsStore.shared.extraBlockedApps = extraBlocked
        }

        isEditing = false
    }

    // MARK: - Text

    private func title(for option: CaptureQuality) -> String {
        switch option {
        case .low: config.lowTitle
        case .medium: config.mediumTitle
        case .high: config.highTitle
        }
    }

    /// What a full-screen capture of this Mac's main display would measure.
    private func exampleSize(for option: CaptureQuality) -> String {
        guard let screen = NSScreen.main else { return "" }

        let size = option.outputSize(
            points: screen.frame.size,
            scale: Double(screen.backingScaleFactor)
        )

        return "\(size.width) × \(size.height)"
    }
}
