import AppKit
import SwiftUI

/// The narrow bar on the left: where you are, and the way elsewhere.
struct RailView: View {
    enum Place {
        case capture, library, settings
    }

    let place: Place
    let go: (Place) -> Void

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 44, height: 44)
                .padding(.bottom, 10)
                .accessibilityLabel("Ollo")

            item(.capture, symbol: "viewfinder", help: "Capture  esc")
            item(.library, symbol: "photo.on.rectangle", help: "Screenshot library  ⌘R")

            Spacer()

            item(.settings, symbol: "gearshape", help: "Settings  \(AppConfig.shared.settings.openHint)")
        }
        .padding(.vertical, 12)
        .frame(width: 60)
        .glassPanel(radius: 30)
    }

    private func item(_ target: Place, symbol: String, help: String) -> some View {
        Button {
            go(target)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(place == target ? Theme.text : Theme.muted)
                .frame(width: 44, height: 44)
                .background(SelectionBackground(isSelected: place == target, radius: 22))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}
