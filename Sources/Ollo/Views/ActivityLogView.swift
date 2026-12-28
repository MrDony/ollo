import AppKit
import SwiftUI

/// What AI programs asked Ollo for. ↑↓ moves, ←→ filters, Return shows the screenshot,
/// ⌘O shows the log file.
struct ActivityLogView: View {
    @State private var entries: [AuditEntry] = []
    @State private var filter: ActivityHistory.Filter = .all
    @State private var selected = 0

    private let accent = Color(red: 0.52, green: 0.47, blue: 0.95)

    private var config: ActivitySettings { AppConfig.shared.activity }

    private var visible: [AuditEntry] { entries.filter(filter.includes) }

    private var current: AuditEntry? {
        visible.indices.contains(selected) ? visible[selected] : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                ForEach(ActivityHistory.Filter.allCases, id: \.self) { option in
                    Button {
                        filter = option
                    } label: {
                        Text(title(for: option))
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(
                                filter == option
                                    ? Color(red: 0.45, green: 0.42, blue: 0.93)
                                    : Color.white.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 7)
                            )
                            .foregroundStyle(filter == option ? .white : .white.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button(action: showFile) {
                    Text(config.showFile)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }

            columns(
                config.timeColumn, config.programColumn, config.actionColumn,
                config.targetColumn, config.resultColumn
            )
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white.opacity(0.42))

            if visible.isEmpty {
                Text(config.empty)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.35))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                rows
            }

            detail

            Text(config.keysHint)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.4))
                .frame(maxWidth: .infinity)
        }
        .onAppear { entries = ActivityHistory.load(from: FileAuditLog.defaultURL) }
        .onChange(of: filter) { _, _ in selected = 0 }
        .onReceive(NotificationCenter.default.publisher(for: .olloNavigateSelection)) { note in
            navigate(note.object as? String)
        }
        .onReceive(NotificationCenter.default.publisher(for: .olloConfirmSelection)) { _ in
            showScreenshot()
        }
        .onReceive(NotificationCenter.default.publisher(for: .olloOpenSelectedScreenshot)) { _ in
            showFile()
        }
    }

    private var rows: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(visible.enumerated()), id: \.offset) { index, entry in
                        row(entry, isSelected: index == selected)
                            .id(index)
                            .onTapGesture { selected = index }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: selected) { _, index in proxy.scrollTo(index) }
        }
    }

    private func row(_ entry: AuditEntry, isSelected: Bool) -> some View {
        columns(
            ActivityHistory.time(entry.time), entry.client, action(of: entry),
            ActivityHistory.target(of: entry), ActivityHistory.result(of: entry),
            resultColor: entry.outcome == "ok"
                ? Color(red: 0.43, green: 0.83, blue: 0.62) : .orange
        )
        .font(.system(size: 11))
        .frame(height: 26)
        .background(
            isSelected ? Color(red: 0.17, green: 0.16, blue: 0.27) : Color.white.opacity(0.025),
            in: RoundedRectangle(cornerRadius: 7)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 7)
                .stroke(isSelected ? accent.opacity(0.9) : .clear, lineWidth: 1)
        }
        .contentShape(Rectangle())
    }

    /// One line of the table; the header uses it too, so the columns stay aligned.
    private func columns(
        _ time: String, _ program: String, _ action: String, _ target: String, _ result: String,
        resultColor: Color? = nil
    ) -> some View {
        HStack(spacing: 10) {
            Text(time).monospacedDigit().frame(width: 82, alignment: .leading)
            Text(program).frame(width: 110, alignment: .leading)
            Text(action).frame(width: 88, alignment: .leading)
            Text(target).frame(maxWidth: .infinity, alignment: .leading)
            Text(result)
                .foregroundStyle(resultColor ?? .white.opacity(0.42))
                .frame(width: 104, alignment: .leading)
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .padding(.horizontal, 10)
    }

    /// The selected entry in full, since the columns cut long names short.
    private var detail: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(current.map { $0.detail } ?? " ")
            Text(current.map { $0.program } ?? " ")
                .foregroundStyle(.white.opacity(0.35))
        }
        .font(.system(size: 10))
        .foregroundStyle(.white.opacity(0.6))
        .lineLimit(1)
        .truncationMode(.middle)
        .padding(.horizontal, 10)
    }

    private func navigate(_ direction: String?) {
        let controls = AppConfig.shared.controls
        let filters = ActivityHistory.Filter.allCases
        let index = filters.firstIndex(of: filter) ?? 0

        switch direction {
        case controls.directionUp: selected = max(selected - 1, 0)
        case controls.directionDown: selected = min(selected + 1, max(visible.count - 1, 0))
        case controls.directionLeft: filter = filters[max(index - 1, 0)]
        case controls.directionRight: filter = filters[min(index + 1, filters.count - 1)]
        default: break
        }
    }

    private func showScreenshot() {
        guard let path = current?.path, FileManager.default.fileExists(atPath: path) else {
            return
        }

        ExternalApp.reveal(URL(fileURLWithPath: path))
    }

    private func showFile() {
        ExternalApp.reveal(FileAuditLog.defaultURL)
    }

    private func action(of entry: AuditEntry) -> String {
        switch entry.command {
        case "capture": config.capture
        case "list-windows": config.listWindows
        case "list-displays": config.listDisplays
        default: entry.command
        }
    }

    private func title(for option: ActivityHistory.Filter) -> String {
        switch option {
        case .all: config.filterAll
        case .captures: config.filterCaptures
        case .failures: config.filterFailures
        }
    }
}
