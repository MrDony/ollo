import AppKit
import SwiftUI

/// Every question Ollo asks, in Ollo's own look. ↑↓ choose, ↵ presses, esc takes the
/// way out.
struct OlloDialog {
    struct Action {
        let label: String
        let symbol: String
        var isDestructive = false
    }

    let title: String
    var message: String?
    /// Facts set apart in a box: what is being asked for, and by whom.
    var detail: [String] = []
    /// The one at `initialSelection` must be the safe or expected one.
    let actions: [Action]
    /// What esc presses.
    let cancelIndex: Int
    var initialSelection = 0
    /// Keys and clicks are ignored for this long after `arm()`, so that one already on
    /// its way to another program cannot answer.
    var armingDelay: TimeInterval = 0

    /// What a key does to a dialog.
    enum Key: Equatable {
        case move(Int), press, cancel

        init?(keyCode: UInt16) {
            switch keyCode {
            case 126, 123: self = .move(-1)  // ↑ ←
            case 125, 124, 48: self = .move(1)  // ↓ → tab
            case 36, 76: self = .press  // return, keypad enter
            case 53: self = .cancel
            default: return nil
            }
        }
    }

    static func index(from selection: Int, moving step: Int, count: Int) -> Int {
        ((selection + step) % count + count) % count
    }

    /// Asks over a window, which takes nothing else until there is an answer. It does
    /// not wait: a modal loop started from a SwiftUI handler leaves the dialog's own
    /// buttons dead to the mouse.
    @MainActor
    func ask(over window: NSWindow, then answer: @escaping (Int) -> Void) {
        // One question at a time.
        guard window.attachedSheet == nil else { return }

        var answered = false
        weak var shown: OlloDialogPanel?
        let panel = OlloDialogPanel(dialog: self) { index in
            guard !answered, let panel = shown else { return }
            answered = true
            window.endSheet(panel)
            panel.orderOut(nil)
            answer(index)
        }
        shown = panel
        window.beginSheet(panel)
    }
}

@MainActor
final class OlloDialogModel: ObservableObject {
    @Published var selection = 0
    /// False while the dialog is not yet taking answers.
    @Published var isArmed = true
}

/// The borderless window a dialog sits in.
final class OlloDialogPanel: NSPanel {
    private let dialog: OlloDialog
    private let model = OlloDialogModel()
    private let onChoice: (Int) -> Void

    init(dialog: OlloDialog, onChoice: @escaping (Int) -> Void) {
        self.dialog = dialog
        self.onChoice = onChoice
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)

        model.selection = dialog.initialSelection
        model.isArmed = dialog.armingDelay <= 0

        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false

        let host = NSHostingView(
            rootView: OlloDialogView(dialog: dialog, model: model, onChoice: onChoice))
        contentView = host
        setContentSize(host.fittingSize)
    }

    override var canBecomeKey: Bool { true }

    /// In the middle of the screen, for a question no window asked.
    func centreOnScreen() {
        guard let area = NSScreen.main?.visibleFrame else { return }
        setFrameOrigin(
            NSPoint(x: area.midX - frame.width / 2, y: area.midY - frame.height / 2))
    }

    var selection: Int { model.selection }
    var isArmed: Bool { model.isArmed }

    /// Call once the dialog is on screen.
    func arm() {
        guard !model.isArmed else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + dialog.armingDelay) { [model] in
            model.isArmed = true
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if !model.isArmed,
            [.keyDown, .leftMouseDown, .leftMouseUp, .rightMouseDown].contains(event.type)
        {
            return
        }

        guard event.type == .keyDown, !event.modifierFlags.contains(.command),
            let key = OlloDialog.Key(keyCode: event.keyCode)
        else { return super.sendEvent(event) }

        // A held key must not answer the next question too.
        if event.isARepeat, key == .press { return }

        switch key {
        case .move(let step):
            model.selection = OlloDialog.index(
                from: model.selection, moving: step, count: dialog.actions.count)
        case .press: onChoice(model.selection)
        case .cancel: onChoice(dialog.cancelIndex)
        }
    }
}

struct OlloDialogView: View {
    let dialog: OlloDialog
    @ObservedObject var model: OlloDialogModel
    let onChoice: (Int) -> Void

    /// Its own light, at rest, whatever the launcher's is doing.
    @StateObject private var light = WaveState()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(nsImage: HaloGlyph.image(side: 30))
                .foregroundStyle(Theme.text)

            ScreenTitle.headline(dialog.title)
                .font(.system(size: 19, weight: .bold))
                .tracking(-0.3)
                .fixedSize(horizontal: false, vertical: true)

            if let message = dialog.message {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !dialog.detail.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(dialog.detail.enumerated()), id: \.offset) { index, line in
                        Text(line)
                            .font(.system(size: index == 0 ? 13 : 10, weight: .medium))
                            .foregroundStyle(index == 0 ? Theme.text : Theme.muted)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassPanel(radius: Theme.smallRadius)
            }

            VStack(spacing: 7) {
                ForEach(dialog.actions.indices, id: \.self) { index in
                    button(index)
                }
            }
            .padding(.top, 4)

            KeyHints(text: "↑↓ move   ↵ choose   esc \(dialog.actions[dialog.cancelIndex].label.lowercased())")
        }
        .padding(22)
        .frame(width: 340)
        .background { GradientWave(state: light, seeThrough: true, corner: Theme.panelRadius) }
        .foregroundStyle(Theme.text)
        .clipShape(RoundedRectangle(cornerRadius: Theme.panelRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.panelRadius)
                .strokeBorder(Theme.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .preferredColorScheme(.dark)
    }

    private func button(_ index: Int) -> some View {
        let action = dialog.actions[index]
        let isSelected = model.selection == index
        let tint = action.isDestructive ? Theme.danger : Theme.accent

        return Button {
            onChoice(index)
        } label: {
            Label(action.label, systemImage: action.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(
                    !action.isDestructive ? Theme.text : isSelected ? Theme.deep : Theme.danger)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(
                    isSelected ? tint : Theme.deep.opacity(0.45),
                    in: RoundedRectangle(cornerRadius: Theme.smallRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.smallRadius)
                        .strokeBorder(isSelected ? tint : Theme.outline, lineWidth: 1)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.isArmed)
        .opacity(model.isArmed ? 1 : 0.5)
    }
}
