// Sources/Ollo/Views/Components/CaptureActionCard.swift
import SwiftUI

struct CaptureActionCard: View {
    let action: CaptureAction
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var isHovered = false  // Track hover state locally to avoid default button flashes

    private let accent = Color(red: 0.52, green: 0.47, blue: 0.95)
    private let cardTint = Color(red: 0.17, green: 0.16, blue: 0.27)
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: action.symbol)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(
                        isSelected
                            ? accent.opacity(0.8)
                            : Color.white.opacity(0.4)
                    )

                Spacer()

                Text(action.shortcut)
                    .font(
                        .system(
                            size: 12,
                            weight: .medium,
                            design: .monospaced
                        )
                    )
                    .foregroundStyle(.white.opacity(0.38))
                    .padding(.horizontal, 10)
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
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 184, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white.opacity(0.035))  // base layer never changes
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(cardTint)
                        .opacity(isSelected ? 1 : (isHovered ? 0.4 : 0))  // only opacity animates
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(accent, lineWidth: 1)
                        .opacity(isSelected ? 0.9 : (isHovered ? 0.4 : 0))
                }
        }
        .scaleEffect(isSelected ? 1.0 : 0.99)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { isHovered = $0 }
        .animation(.smooth(duration: 0.12), value: isSelected)
        .animation(.smooth(duration: 0.12), value: isHovered)
        .accessibilityLabel("\(action.title). \(action.subtitle)")
    }
}
