// ScreenshotToastView.swift
import AppKit
import SwiftUI

public struct ToastPayload: Sendable {
    let id = UUID()
    public let title: String
    public let message: String
    public let thumbnailUrl: URL?
    public let type: String
}

struct ScreenshotToastView: View {
    let title: String
    let message: String
    let thumbnailUrl: URL?
    let type: String
    /// Told while the picture is being dragged out, so the toast is not taken away.
    var onDrag: (Bool) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let thumbnailUrl {
                ThumbnailView(url: thumbnailUrl, maxPixel: 208)
                    .frame(width: 104, height: 70)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay { DragSource(url: thumbnailUrl, onDrag: onDrag) }
            }
            VStack(alignment: .leading, spacing: 5) {
                Label(
                    title,
                    systemImage: type == GeneralUtils.ERROR_TOAST_TYPE ? "exclamationmark.circle.fill" : "checkmark.circle.fill"
                )
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(type == GeneralUtils.ERROR_TOAST_TYPE ? Theme.warning : Theme.text)

                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)

                if let thumbnailUrl {
                    Text(thumbnailUrl.path)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(2)
                        .textSelection(.enabled)
                        .help(thumbnailUrl.path)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: 430, alignment: .leading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(Theme.ink.opacity(0.96))
                // A breath of the wave's colours, so a toast on the desktop is recognisably Ollo's.
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(
                        LinearGradient(
                            colors: [.clear, Theme.accent.opacity(0.14), Theme.accent.opacity(0.3)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius)
                .stroke(Theme.line, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
        .accessibilityElement(children: .combine)
    }
}
