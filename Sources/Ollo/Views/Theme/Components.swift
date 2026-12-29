import SwiftUI

/// The background of a selectable row or tile: a soft fill where the cursor is.
struct SelectionBackground: View {
    let isSelected: Bool
    var radius: CGFloat = Theme.radius
    var resting: Color = .clear
    @Environment(\.railFocused) private var railFocused

    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            // The cursor is in one place: while it is in the side bar, not here.
            .fill(isSelected && !railFocused ? Theme.selection : resting)
            .animation(.easeOut(duration: 0.15), value: isSelected)
    }
}

/// A small choice in a row of choices: outlined, and filled when chosen.
struct Chip: View {
    let text: String
    let isSelected: Bool
    var symbol: String?

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol)
            }
            Text(text)
        }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(
                isSelected ? Theme.accent : Theme.deep.opacity(0.35),
                in: RoundedRectangle(cornerRadius: Theme.smallRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.smallRadius)
                    .strokeBorder(isSelected ? Theme.accent : Theme.outline, lineWidth: 1))
            .foregroundStyle(Theme.text)
    }
}

/// A key to press.
struct KeyCap: View {
    let key: String

    var body: some View {
        Text(key)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(Theme.focus)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.outline, lineWidth: 1))
    }
}

/// The line of keys at the bottom of a screen.
struct KeyHints: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10))
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity)
    }
}

/// The title of a screen: a headline with its last word in violet.
struct ScreenTitle: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Self.headline(title)
                .font(.system(size: 23, weight: .bold))
                .tracking(-0.4)
                .lineLimit(1)
                .fixedSize()

            Spacer(minLength: 8)

            if let detail {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
        }
    }

    static func headline(_ title: String) -> Text {
        guard let space = title.lastIndex(of: " ") else { return Text(title) }
        let last = Text(title[title.index(after: space)...]).foregroundStyle(Theme.highlight)
        return Text("\(Text(title[...space]))\(last)")
    }
}

extension View {
    /// Thin dark glass with a violet hairline, laid over the light.
    func glassPanel(radius: CGFloat = Theme.panelRadius) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius)
                .fill(Theme.panel)
        }
        .overlay {
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(Theme.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

extension EnvironmentValues {
    /// True inside a page while the arrow keys belong to the side bar.
    @Entry var railFocused = false
}
