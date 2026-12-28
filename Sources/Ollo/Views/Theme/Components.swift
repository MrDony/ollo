import SwiftUI

/// Viewfinder corners: Ollo's mark for "this is what you have selected".
struct CornerBrackets: Shape {
    var radius: CGFloat
    var arm: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.width / 2, rect.height / 2)
        let reach = max(arm, r)
        var path = Path()

        // Each corner: a short straight run, the rounded turn, another short run.
        func corner(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
            path.move(to: CGPoint(x: x, y: y + dy * reach))
            path.addLine(to: CGPoint(x: x, y: y + dy * r))
            path.addQuadCurve(to: CGPoint(x: x + dx * r, y: y), control: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + dx * reach, y: y))
        }

        corner(rect.minX, rect.minY, 1, 1)
        corner(rect.maxX, rect.minY, -1, 1)
        corner(rect.minX, rect.maxY, 1, -1)
        corner(rect.maxX, rect.maxY, -1, -1)
        return path
    }
}

/// The background of a selectable row or tile.
struct SelectionBackground: View {
    let isSelected: Bool
    var radius: CGFloat = Theme.radius
    var resting: Color = .clear

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius)
                .fill(isSelected ? Theme.selection : resting)

            CornerBrackets(radius: radius)
                .stroke(Theme.focus, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .padding(1)
                .opacity(isSelected ? 1 : 0)
                // The corners close in on the selection as it arrives.
                .scaleEffect(isSelected ? 1 : 1.03)
        }
        .animation(Theme.motion, value: isSelected)
    }
}

/// A small choice in a row of choices.
struct Chip: View {
    let text: String
    let isSelected: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(
                isSelected ? Theme.accent : Theme.raised,
                in: RoundedRectangle(cornerRadius: Theme.smallRadius))
            .foregroundStyle(isSelected ? Color.white : Theme.secondary)
    }
}

/// A key to press.
struct KeyCap: View {
    let key: String

    var body: some View {
        Text(key)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line, lineWidth: 1))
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

/// The title of a screen.
struct ScreenTitle: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))

            Spacer(minLength: 8)

            if let detail {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
        }
    }
}

extension View {
    /// Dark glass with a hairline edge, laid over the wave.
    func glassPanel(radius: CGFloat = Theme.panelRadius) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius)
                .fill(Theme.panel)
                .shadow(color: .black.opacity(0.4), radius: 24, y: 14)
        }
        .overlay {
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(Theme.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}
