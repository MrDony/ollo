
import SwiftUI

struct CaptureActionCard: View {
    let action: CaptureAction
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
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
                        .font(
                            .system(
                                size: 11,
                                weight: .medium,
                                design: .monospaced
                            )
                        )
                        .foregroundStyle(.white.opacity(0.38))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            .white.opacity(0.055),
                            in: RoundedRectangle(cornerRadius: 6)
                        )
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
                        .foregroundStyle(
                            .white.opacity(isSelected ? 0.75 : 0.25)
                        )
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
                            ? Color(
                                red: 0.52,
                                green: 0.47,
                                blue: 0.95
                            ).opacity(0.9)
                            : Color.white.opacity(0.07),
                        lineWidth: 1
                    )
            }
            .scaleEffect(isSelected ? 1.0 : 0.99)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(action.title). \(action.subtitle)")
    }
}
