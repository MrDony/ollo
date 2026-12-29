import SwiftUI

/// The narrow bar on the left: where you are, the way elsewhere, and the keys for it.
struct RailView: View {
    enum Place: CaseIterable {
        case capture, library, settings
    }

    let place: Place
    /// True while the arrow keys move through this bar rather than the page.
    let isFocused: Bool
    let go: (Place) -> Void

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: HaloGlyph.image(side: 30))
                .renderingMode(.template)
                .foregroundStyle(Theme.text)
                .frame(width: 44, height: 40)
                .padding(.bottom, 10)
                .accessibilityLabel("Ollo")

            item(.capture, symbol: "viewfinder", key: "esc", name: "Capture")
            item(.library, symbol: "photo.on.rectangle", key: "⌘R", name: "Screenshot library")

            Spacer()

            item(.settings, symbol: "gearshape", key: AppConfig.shared.settings.openHint, name: "Settings")
        }
        .padding(.vertical, 12)
        .frame(width: 60)
        .glassPanel(radius: 30)
    }

    private func item(_ target: Place, symbol: String, key: String, name: String) -> some View {
        Button {
            go(target)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(place == target ? Theme.text : Theme.muted)
                    .frame(width: 42, height: 42)
                    .background(SelectionBackground(isSelected: place == target, radius: 21))
                    .overlay(
                        Circle().strokeBorder(Theme.focus, lineWidth: 1)
                            .opacity(isFocused && place == target ? 1 : 0))

                Text(key)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(name)  \(key)")
        .accessibilityLabel("\(name)  \(key)")
    }
}
