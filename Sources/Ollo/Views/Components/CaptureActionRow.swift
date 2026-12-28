// Sources/Ollo/Views/Components/CaptureActionRow.swift
import SwiftUI

struct CaptureActionRow: View {
    let action: CaptureAction
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: action.symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(isSelected ? Theme.focus : Theme.muted)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(action.title)
                    .font(.system(size: 14, weight: .semibold))

                Text(action.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? Theme.secondary : Theme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            KeyCap(key: action.shortcut)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .background(SelectionBackground(isSelected: isSelected, radius: 29))
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(action.title). \(action.subtitle)")
    }
}
