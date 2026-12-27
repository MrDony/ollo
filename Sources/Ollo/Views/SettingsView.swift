// Sources/Ollo/Views/SettingsView.swift
import AppKit
import SwiftUI

struct SettingsView: View {
    @State private var quality = SettingsStore.shared.captureQuality
    @State private var approvedPrograms = ConsentStore.shared.allowed

    private var config: SettingsPageSettings {
        AppConfig.shared.settings
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(config.title)
                    .font(.title2.bold())

                Text(config.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Text(config.qualityHeading)
                .font(.system(size: 13, weight: .semibold))

            VStack(spacing: 10) {
                ForEach(CaptureQuality.allCases) { option in
                    qualityRow(option)
                }
            }

            Text(config.qualityHint)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            Divider()

            aiAccessSection

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: quality) { _, newValue in
            SettingsStore.shared.captureQuality = newValue
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .olloNavigateSelection)
        ) { notification in
            guard let direction = notification.object as? String else { return }

            let controls = AppConfig.shared.controls

            switch direction {
            case controls.directionUp, controls.directionLeft:
                move(-1)
            case controls.directionDown, controls.directionRight:
                move(1)
            default:
                break
            }
        }
    }

    private var aiAccessSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(config.aiAccessHeading)
                .font(.system(size: 13, weight: .semibold))

            Text(config.aiAccessHint)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            if approvedPrograms.isEmpty {
                Text(config.aiAccessEmpty)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(approvedPrograms, id: \.self) { program in
                            approvedRow(program)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: 110)
            }
        }
    }

    private func approvedRow(_ program: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text((program as NSString).lastPathComponent)
                    .font(.system(size: 12, weight: .medium))

                Text(program)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 4)

            Button(config.aiAccessRevoke) {
                ConsentStore.shared.revoke(program)
                approvedPrograms = ConsentStore.shared.allowed
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
    }

    private func qualityRow(_ option: CaptureQuality) -> some View {
        let isSelected = quality == option

        return Button {
            quality = option
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title(for: option))
                        .font(.system(size: 13, weight: .semibold))

                    Text(detail(for: option))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                Text(exampleSize(for: option))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.65))

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(
                        isSelected
                            ? Color(red: 0.52, green: 0.47, blue: 0.95)
                            : Color.white.opacity(0.25)
                    )
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected
                    ? Color(red: 0.17, green: 0.16, blue: 0.27)
                    : Color.white.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        isSelected
                            ? Color(red: 0.52, green: 0.47, blue: 0.95).opacity(0.9)
                            : Color.white.opacity(0.07),
                        lineWidth: 1
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func move(_ offset: Int) {
        let all = CaptureQuality.allCases
        guard let index = all.firstIndex(of: quality) else { return }

        quality = all[min(max(index + offset, 0), all.count - 1)]
    }

    private func title(for option: CaptureQuality) -> String {
        switch option {
        case .low: config.lowTitle
        case .medium: config.mediumTitle
        case .high: config.highTitle
        }
    }

    private func detail(for option: CaptureQuality) -> String {
        switch option {
        case .low: config.lowDetail
        case .medium: config.mediumDetail
        case .high: config.highDetail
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
