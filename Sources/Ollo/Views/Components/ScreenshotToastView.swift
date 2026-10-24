
import AppKit
import SwiftUI

struct ScreenshotToastView: View {
    let title: String
    let message: String
    let screenshotURL: URL?
    let isError: Bool

    private var thumbnail: NSImage? {
        guard let screenshotURL else { return nil }
        return NSImage(contentsOf: screenshotURL)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 104, height: 70)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(isError ? .orange : .green)
                    .frame(width: 32, height: 32)
            }

            VStack(alignment: .leading, spacing: 5) {
                Label(
                    title,
                    systemImage: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill"
                )
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isError ? .orange : .white)

                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2)

                if let screenshotURL {
                    Text(screenshotURL.path)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(2)
                        .textSelection(.enabled)
                        .help(screenshotURL.path)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: 430, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
        .accessibilityElement(children: .combine)
    }
}
