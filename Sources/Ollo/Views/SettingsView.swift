// Sources/Ollo/Views/SettingsView.swift
import AppKit
import SwiftUI

/// Settings, built to be driven from the keyboard: one list of rows, ↑↓ to move,
/// ←→ to change the quality, Return for the row's action.
struct SettingsView: View {
    /// True while a blocked app's name is being typed. The launcher uses it to make
    /// Escape end the typing before it leaves Settings.
    @Binding var isEditing: Bool

    @State private var quality = SettingsStore.shared.captureQuality
    @State private var approvedPrograms = ConsentStore.shared.allowed
    @State private var extraBlocked = SettingsStore.shared.extraBlockedApps
    @State private var newBlockedApp = ""
    @State private var focus: Row = .quality
    @FocusState private var fieldFocused: Bool

    private enum Row: Hashable {
        case quality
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
        [.quality]
            + approvedPrograms.map(Row.program)
            + extraBlocked.map(Row.blocked)
            + [.addBlocked, .activityLog]
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        section(config.captureHeading) {
                            qualityRow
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
        .onChange(of: quality) { _, newValue in
            SettingsStore.shared.captureQuality = newValue
        }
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
            guard !isEditing, let direction = notification.object as? String else { return }

            handleNavigation(direction)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloConfirmSelection)
        ) { _ in
            if isEditing {
                commitNewBlockedApp()
            } else {
                activate(focus)
            }
        }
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

        case controls.directionLeft where focus == .quality:
            changeQuality(-1)

        case controls.directionRight where focus == .quality:
            changeQuality(1)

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
        case .quality:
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
            openActivityLog()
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

    private func openActivityLog() {
        let url = FileAuditLog.defaultURL

        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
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
