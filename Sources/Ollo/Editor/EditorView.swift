import AppKit
import SwiftUI

private enum Palette {
    static let accent = Theme.accent
    static let chip = Theme.ink.opacity(0.82)
}

/// A small rounded chip, like the shortcut chips in the launcher.
private struct ToolChip: ButtonStyle {
    var active = false
    var prominent = false
    /// No outline or fill until chosen: for buttons that sit together.
    var quiet = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(active || prominent ? .white : .white.opacity(0.75))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(
                active || prominent ? Palette.accent : quiet ? Color.clear : Palette.chip,
                in: RoundedRectangle(cornerRadius: Theme.smallRadius)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.smallRadius)
                    .strokeBorder(
                        active || prominent ? Palette.accent : quiet ? Color.clear : Theme.outline,
                        lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct EditorView: View {
    let sourceURL: URL
    let base: CGImage
    let onClose: () -> Void
    /// Tells the window whether there is unsaved work.
    let onModified: (Bool) -> Void

    @State private var history = EditorHistory()
    @State private var displayImage: CGImage
    @State private var tool: EditorTool = .rectangle
    @State private var color: EditorColor = .red
    @State private var colorBeforeHighlight: EditorColor = .red
    @State private var size: CGFloat = MarkSize.medium.scale
    /// The press in progress: what it holds, and where it began and is now.
    @State private var dragging: (target: EditorTarget, start: CGPoint, end: CGPoint)?
    @State private var selectedID: UUID?
    /// Where the label being typed starts, and which one it replaces.
    @State private var textPoint: CGPoint?
    @State private var editingID: UUID?
    @State private var textValue = ""
    @State private var status = ""
    /// Looking for secrets to hide.
    @State private var searching = false
    /// Set once the picture first saved over is safely in the Trash.
    @State private var originalKept = false
    /// The mark that was already selected when the current press began.
    @State private var clickedAgain: UUID?
    @FocusState private var textFocused: Bool
    @FocusState private var rootFocused: Bool

    init(
        sourceURL: URL, base: CGImage, onClose: @escaping () -> Void,
        onModified: @escaping (Bool) -> Void
    ) {
        self.onModified = onModified
        self.sourceURL = sourceURL
        self.base = base
        self.onClose = onClose
        _displayImage = State(initialValue: base)
    }

    private var document: EditorDocument { history.current }
    private var unit: CGFloat { EditorRenderer.unit(for: imageSize) }
    private var selected: Annotation? { document.annotations.first { $0.id == selectedID } }
    private var imageSize: CGSize {
        CGSize(width: displayImage.width, height: displayImage.height)
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            canvasArea
            statusBar
        }
        .background { GradientWave() }
        .preferredColorScheme(.dark)
        .focusable()
        .focused($rootFocused)
        .focusEffectDisabled()
        .onAppear { rootFocused = true }
        .onKeyPress(phases: .down) { press in handleKey(press) }
        .onExitCommand { escape() }
        .onChange(of: history.isModified) { _, modified in onModified(modified) }
        .onChange(of: document.quarterTurns) { _, turns in
            displayImage = EditorRenderer.rotated(base, quarterTurns: turns)
        }
    }

    // MARK: - Toolbar

    /// A button that is only an icon; its name and keys are in the tooltip.
    private func iconButton(
        _ symbol: String, _ name: String, keys: String, active: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 18, height: 16)
        }
        .buttonStyle(ToolChip(active: active, quiet: true))
        .help("\(name)  \(keys)")
        .accessibilityLabel(name)
    }

    /// What you do: leave, pick a tool, step back, and save.
    private var toolbar: some View {
        HStack(spacing: 8) {
            Button { leave() } label: {
                Label("Library", systemImage: "chevron.left")
            }
            .buttonStyle(ToolChip())
            .keyboardShortcut("w", modifiers: .command)
            .help("Back to the library  ⌘W or esc")

            HStack(spacing: 2) {
                ForEach(EditorTool.allCases, id: \.self) { item in
                    iconButton(
                        icon(for: item), label(for: item), keys: key(for: item).uppercased(),
                        active: tool == item
                    ) { select(item) }
                }
            }
            .padding(3)
            .background(Palette.chip, in: RoundedRectangle(cornerRadius: 12))

            Spacer(minLength: 8)

            HStack(spacing: 2) {
                Group {
                    iconButton("arrow.uturn.backward", "Undo", keys: "⌘Z") { undo() }
                        .keyboardShortcut("z", modifiers: .command)
                        .disabled(!history.canUndo)
                    iconButton("arrow.uturn.forward", "Redo", keys: "⇧⌘Z") { redo() }
                        .keyboardShortcut("z", modifiers: [.command, .shift])
                        .disabled(!history.canRedo)
                    iconButton("rotate.right", "Rotate", keys: "⌘R") { rotate() }
                        .keyboardShortcut("r", modifiers: .command)
                    iconButton("doc.on.doc", "Copy picture", keys: "⌘C") { copy() }
                        .keyboardShortcut("c", modifiers: .command)
                }
                // While typing, these keys belong to the words.
                .disabled(textPoint != nil)
                iconButton("plus.rectangle.on.rectangle", "Save as a copy", keys: "⇧⌘S") { saveCopy() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                iconButton("eye.slash", "Hide secrets", keys: "⇧⌘H") { hideSecrets() }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                    .disabled(searching)
                iconButton("sparkles", "Send to AI", keys: "⌘↵") { sendToAI() }
                    .keyboardShortcut(.return, modifiers: .command)
            }

            Button { save() } label: {
                Label("Save", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(ToolChip(prominent: true))
            .keyboardShortcut("s", modifiers: .command)
            .help("Save  ⌘S")
        }
        .padding(.horizontal, 14)
        .padding(.top, 34)  // room for the window buttons
        .padding(.bottom, 10)
    }

    private func icon(for tool: EditorTool) -> String {
        switch tool {
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .text: "textformat"
        case .step: "1.circle"
        case .highlight: "highlighter"
        case .blur: "drop.halffull"
        case .cover: "rectangle.fill"
        case .crop: "crop"
        }
    }

    private var colorSwatches: some View {
        HStack(spacing: 7) {
            ForEach(Array(EditorColor.allCases.enumerated()), id: \.element) { index, item in
                Button { setColor(item) } label: {
                    Circle()
                        .fill(Color(cgColor: item.cgColor))
                        .frame(width: 14, height: 14)
                        // So that black shows on the dark bar.
                        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                        .overlay(
                            Circle().stroke(
                                Palette.accent.opacity(color == item ? 1 : 0), lineWidth: 2
                            ).padding(-3))
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .help("\(index + 1) \(item.rawValue)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Palette.chip, in: RoundedRectangle(cornerRadius: 8))
    }

    /// How it looks: colour and size, what can be done to the selection, and a hint.
    private var statusBar: some View {
        HStack(spacing: 8) {
            colorSwatches

            HStack(spacing: 2) {
                ForEach(MarkSize.allCases, id: \.self) { item in
                    Button { setSize(item.scale) } label: { Text(item.label).frame(minWidth: 14) }
                        .buttonStyle(ToolChip(active: abs(size - item.scale) < 0.01, quiet: true))
                }
            }
            .help("Line and text size  [ ]")

            // In words, and with any tool, so that cancelling a crop is easy to find.
            if document.crop != nil {
                Button { clearCrop() } label: { Label("Remove crop", systemImage: "xmark") }
                    .buttonStyle(ToolChip())
                    .help("Remove crop  X")
            }

            if selected != nil, textPoint == nil {
                iconButton("plus.square.on.square", "Duplicate", keys: "⌘D") { duplicate() }
                    .keyboardShortcut("d", modifiers: .command)
                iconButton("trash", "Delete", keys: "⌫") { deleteSelected() }
            }

            Spacer(minLength: 8)

            if status.hasPrefix("Saved") || status == "Copied" {
                Circle()
                    .fill(Theme.success)
                    .frame(width: 6, height: 6)
            }
            Text(status.isEmpty ? hint : status)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
                .truncationMode(.tail)

            Text(dimensions)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.4))
                .fixedSize()
        }
        .padding(.leading, 14)
        .padding(.trailing, 34)  // clear of the corner sparkle
        .padding(.vertical, 10)
    }

    private var dimensions: String {
        let full = "\(Int(imageSize.width)) × \(Int(imageSize.height))"
        guard let crop = preview.crop else { return full }
        return "\(Int(crop.width)) × \(Int(crop.height)) of \(full)"
    }

    private var hint: String {
        if textPoint != nil { return "Type, then ↵ or click elsewhere · esc cancels" }
        if tool == .crop {
            return document.crop == nil
                ? "Drag the area to keep" : "Drag inside to move · click outside or esc removes the crop"
        }
        switch selected?.kind {
        case .step:
            return "Drag to move · ⌫ deletes and renumbers"
        case .rectangle, .ellipse, .line, .arrow, .highlight, .blur, .cover:
            return "Drag to move, handles to resize · arrows nudge · ⌫ deletes"
        case .text:
            return "Click again or ↵ to edit · drag the handle to resize · ⌫ deletes"
        case nil:
            return switch tool {
            case .rectangle: "Drag to draw a box · ⇧ makes it square"
            case .ellipse: "Drag to draw an oval · ⇧ makes it a circle"
            case .line: "Drag to draw a line · ⇧ keeps it straight"
            case .arrow: "Drag to draw an arrow · click a mark to select it"
            case .step: "Click to place the next number"
            case .highlight: "Drag over what to highlight"
            case .blur: "Drag over what to soften · for passwords use Cover (H)"
            case .cover: "Drag over what to hide completely"
            default: "Click to type · click a mark to select it"
            }
        }
    }

    // MARK: - Canvas

    /// The document as it would be if the press were released now.
    private var preview: EditorDocument {
        guard let dragging else { return document }
        var result = document
        apply(dragging.target, from: dragging.start, to: dragging.end, to: &result, minimumDrag: 0)
        return result
    }

    private var canvasArea: some View {
        GeometryReader { geo in
            let k = min(geo.size.width / imageSize.width, geo.size.height / imageSize.height, 1)
            let w = imageSize.width * k
            let h = imageSize.height * k
            let origin = CGPoint(x: (geo.size.width - w) / 2, y: (geo.size.height - h) / 2)

            ZStack(alignment: .topLeading) {
                Image(decorative: displayImage, scale: 1)
                    .resizable()
                    .frame(width: w, height: h)

                Canvas { context, _ in
                    drawMarks(in: &context, scale: k)
                }
                .frame(width: w, height: h)
                .allowsHitTesting(false)

                Color.clear
                    .frame(width: w, height: h)
                    .contentShape(Rectangle())
                    .gesture(drag(scale: k))
                    .onContinuousHover { phase in hover(phase, scale: k) }

                if let textPoint {
                    let points = EditorRenderer.fontSize(unit: unit) * size * k
                    TextField("Text", text: $textValue)
                        .textFieldStyle(.plain)
                        .font(.system(size: points, weight: .bold))
                        .foregroundStyle(Color(cgColor: color.cgColor))
                        .focused($textFocused)
                        .fixedSize()
                        .frame(minWidth: 60, alignment: .leading)
                        .background(.black.opacity(0.35))
                        .offset(x: textPoint.x * k, y: textPoint.y * k)
                        .onSubmit { commitText() }
                        .onExitCommand { escape() }
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .position(x: origin.x + w / 2, y: origin.y + h / 2)
        }
        .padding(10)
        .background(Theme.ink.opacity(0.94), in: RoundedRectangle(cornerRadius: Theme.radius))
        .padding(.horizontal, 14)
    }

    private func target(at point: CGPoint, scale k: CGFloat) -> EditorTarget {
        EditorInteraction.target(
            at: point, tool: tool, document: document, selected: selectedID,
            tolerance: 9 / k, unit: unit)
    }

    @discardableResult
    private func apply(
        _ target: EditorTarget, from start: CGPoint, to end: CGPoint,
        to document: inout EditorDocument, minimumDrag: CGFloat
    ) -> UUID? {
        EditorInteraction.apply(
            target, from: start, to: end, to: &document, tool: tool, color: color, size: size,
            bounds: CGRect(origin: .zero, size: imageSize), unit: unit, minimumDrag: minimumDrag)
    }

    private func drag(scale k: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let end = clamp(value.location, scale: k)
                if let press = dragging {
                    dragging?.end = constrain(end, in: press)
                    return
                }

                let start = clamp(value.startLocation, scale: k)
                status = ""

                // A press elsewhere finishes the label being typed, and does no more.
                if textPoint != nil {
                    commitText()
                    selectedID = nil
                    clickedAgain = nil
                    return
                }

                let held = target(at: start, scale: k)
                if case .move(let id) = held { pick(id, unless: selectedID) }
                dragging = (held, start, end)
            }
            .onEnded { value in
                guard let press = dragging else { return }
                dragging = nil
                let end = constrain(clamp(value.location, scale: k), in: press)
                let minimum = 4 / k
                let clicked = hypot(end.x - press.start.x, end.y - press.start.y) <= minimum

                // A second click on a label opens it for editing.
                if clicked, case .move(let id) = press.target, clickedAgain == id,
                    case .text = selected?.kind {
                    edit(id)
                    return
                }

                var next = document
                let chosen = apply(
                    press.target, from: press.start, to: end, to: &next, minimumDrag: minimum)
                history.apply { $0 = next }

                switch press.target {
                case .draw where tool == .text:
                    selectedID = nil
                    begin(at: press.start)
                case .draw, .move, .resize:
                    selectedID = chosen
                case .cropDraw, .cropMove, .cropResize:
                    break
                }
                clickedAgain = selectedID
                // A label resized by its handle keeps that size in the toolbar.
                if let selected { size = selected.size }
            }
    }

    /// ⇧ squares up what is being drawn.
    private func constrain(
        _ end: CGPoint, in press: (target: EditorTarget, start: CGPoint, end: CGPoint)
    ) -> CGPoint {
        guard press.target == .draw, NSEvent.modifierFlags.contains(.shift) else { return end }
        return EditorInteraction.constrained(end, from: press.start, tool: tool)
    }

    /// Selecting a mark shows its colour and size in the toolbar.
    private func pick(_ id: UUID, unless current: UUID?) {
        clickedAgain = current
        selectedID = id
        guard let mark = document.annotations.first(where: { $0.id == id }) else { return }
        color = mark.color
        size = mark.size
    }

    private func hover(_ phase: HoverPhase, scale k: CGFloat) {
        guard case .active(let location) = phase, dragging == nil else {
            if case .ended = phase { NSCursor.arrow.set() }
            return
        }

        let cursor: NSCursor =
            switch target(at: clamp(location, scale: k), scale: k) {
            case .move, .cropMove: .openHand
            case .resize(_, .box(let edges)), .cropResize(let edges):
                edges == .left || edges == .right
                    ? .resizeLeftRight
                    : edges == .top || edges == .bottom ? .resizeUpDown : .crosshair
            case .resize: .pointingHand
            case .draw: tool == .text ? .iBeam : .crosshair
            case .cropDraw: .crosshair
            }
        cursor.set()
    }

    private func clamp(_ p: CGPoint, scale k: CGFloat) -> CGPoint {
        CGPoint(
            x: min(max(p.x / k, 0), imageSize.width),
            y: min(max(p.y / k, 0), imageSize.height))
    }

    private func drawMarks(in context: inout GraphicsContext, scale k: CGFloat) {
        let shown = preview

        // The same order as the saved picture: what hides goes under every other mark.
        for mark in shown.annotations where mark.kind.hides {
            let area = EditorRenderer.normalized(mark.start, mark.end)
            if mark.kind == .cover {
                context.fill(
                    Path(area.applying(CGAffineTransform(scaleX: k, y: k))),
                    with: .color(Color(cgColor: EditorRenderer.coverColor)))
            } else if let mosaic = EditorRenderer.mosaic(of: displayImage, in: area, unit: unit) {
                context.draw(
                    Image(decorative: mosaic.image, scale: 1).interpolation(.none),
                    in: mosaic.area.applying(CGAffineTransform(scaleX: k, y: k)))
            }
        }

        for mark in shown.annotations where mark.id != editingID {
            let a = CGPoint(x: mark.start.x * k, y: mark.start.y * k)
            let b = CGPoint(x: mark.end.x * k, y: mark.end.y * k)
            let shade = Color(cgColor: mark.color.cgColor)
            let style = StrokeStyle(
                lineWidth: EditorRenderer.lineWidth(unit: unit) * mark.size * k,
                lineCap: .round, lineJoin: .round)
            switch mark.kind {
            case .blur, .cover:
                break  // drawn first, below
            case .highlight:
                context.fill(
                    Path(EditorRenderer.normalized(a, b)),
                    with: .color(shade.opacity(EditorRenderer.highlightOpacity)))
            case .step:
                let box = mark.bounds(unit: unit).applying(CGAffineTransform(scaleX: k, y: k))
                context.fill(Path(ellipseIn: box), with: .color(shade))
                context.draw(
                    Text("\(shown.stepNumber(of: mark.id) ?? 1)")
                        .font(.system(
                            size: EditorRenderer.fontSize(unit: unit) * mark.size * k,
                            weight: .bold))
                        .foregroundColor(Color(nsColor: EditorRenderer.numberColor(on: mark.color))),
                    at: CGPoint(x: box.midX, y: box.midY))
            case .rectangle:
                context.stroke(Path(EditorRenderer.normalized(a, b)), with: .color(shade), style: style)
            case .ellipse:
                context.stroke(
                    Path(ellipseIn: EditorRenderer.normalized(a, b)), with: .color(shade), style: style)
            case .line:
                var line = Path()
                line.move(to: a)
                line.addLine(to: b)
                context.stroke(line, with: .color(shade), style: style)
            case .arrow:
                var line = Path()
                line.move(to: a)
                line.addLine(to: b)
                context.stroke(line, with: .color(shade), style: style)
                let head = EditorRenderer.arrowHead(
                    from: mark.start, to: mark.end, unit: unit, size: mark.size
                )
                .map { CGPoint(x: $0.x * k, y: $0.y * k) }
                var barbs = Path()
                barbs.move(to: head[0])
                barbs.addLine(to: head[1])
                barbs.addLine(to: head[2])
                context.stroke(barbs, with: .color(shade), style: style)
            case .text(let string):
                let text = Text(string)
                    .font(.system(size: EditorRenderer.fontSize(unit: unit) * mark.size * k, weight: .bold))
                    .foregroundColor(shade)
                context.draw(text, at: a, anchor: .topLeading)
            }
        }

        // Dim what the crop will remove.
        if let area = shown.crop {
            let r = CGRect(x: area.minX * k, y: area.minY * k, width: area.width * k, height: area.height * k)
            var dim = Path(CGRect(x: 0, y: 0, width: imageSize.width * k, height: imageSize.height * k))
            dim.addRect(r)
            context.fill(dim, with: .color(.black.opacity(0.55)), style: FillStyle(eoFill: true))
            context.stroke(Path(r), with: .color(.white), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            if tool == .crop {
                for handle in EditorInteraction.handles(of: area) {
                    drawHandle(at: handle.at, in: &context, scale: k)
                }
            }
        }

        // The selected mark shows its handles.
        if tool != .crop, editingID == nil,
            let chosen = shown.annotations.first(where: { $0.id == selectedID }) {
            if chosen.kind == .step {
                context.stroke(
                    Path(ellipseIn: chosen.bounds(unit: unit)
                        .applying(CGAffineTransform(scaleX: k, y: k)).insetBy(dx: -3, dy: -3)),
                    with: .color(.white), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            if case .text = chosen.kind {
                let box = chosen.bounds(unit: unit)
                let r = CGRect(x: box.minX * k, y: box.minY * k, width: box.width * k, height: box.height * k)
                context.stroke(Path(r), with: .color(.white), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            for handle in chosen.grips(unit: unit) {
                drawHandle(at: handle.at, in: &context, scale: k)
            }
        }
    }

    private func drawHandle(at point: CGPoint, in context: inout GraphicsContext, scale k: CGFloat) {
        let dot = CGRect(x: point.x * k - 5, y: point.y * k - 5, width: 10, height: 10)
        context.fill(Path(ellipseIn: dot), with: .color(.white))
        context.stroke(Path(ellipseIn: dot), with: .color(Palette.accent), lineWidth: 2)
    }

    // MARK: - Actions

    private func label(for tool: EditorTool) -> String {
        switch tool {
        case .rectangle: return "Box"
        case .ellipse: return "Circle"
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .text: return "Text"
        case .step: return "Numbered step"
        case .highlight: return "Highlight"
        case .blur: return "Blur"
        case .cover: return "Cover"
        case .crop: return "Crop"
        }
    }

    private func key(for tool: EditorTool) -> String {
        switch tool {
        case .rectangle: return "r"
        case .ellipse: return "o"
        case .line: return "l"
        case .arrow: return "a"
        case .text: return "t"
        case .step: return "n"
        case .highlight: return "m"
        case .blur: return "b"
        case .cover: return "h"
        case .crop: return "c"
        }
    }

    private func select(_ item: EditorTool) {
        commitText()
        // The highlighter starts yellow, and gives the colour back afterwards.
        if item == .highlight, tool != .highlight {
            colorBeforeHighlight = color
            color = .yellow
        } else if tool == .highlight, item != .highlight {
            color = colorBeforeHighlight
        }
        tool = item
        if item == .crop { selectedID = nil }
        status = ""
        rootFocused = true
    }

    private func setColor(_ value: EditorColor) {
        color = value
        restyle { $0.color = value }
    }

    private func setSize(_ value: CGFloat) {
        size = value
        restyle { $0.size = value }
    }

    /// Applies a change of colour or size to the selected mark. A label being typed
    /// takes it when it is committed.
    private func restyle(_ change: (inout Annotation) -> Void) {
        status = ""
        if textPoint != nil {
            textFocused = true
            return
        }
        rootFocused = true
        guard let id = selectedID else { return }
        history.apply { EditorInteraction.change(id, in: &$0, change) }
    }

    private func deleteSelected() {
        guard let id = selectedID else { return }
        history.apply { $0.annotations.removeAll { $0.id == id } }
        selectedID = nil
        rootFocused = true
    }

    private func duplicate() {
        guard let original = selected else { return }
        let offset = 14 * unit
        var copy = Annotation(
            kind: original.kind, start: original.start, end: original.end, color: original.color)
        copy.size = original.size
        copy = copy.moved(dx: offset, dy: offset)
        history.apply { $0.annotations.append(copy) }
        selectedID = copy.id
        rootFocused = true
    }

    private func nudge(dx: CGFloat, dy: CGFloat) {
        guard let id = selectedID else { return }
        history.apply { EditorInteraction.change(id, in: &$0) { $0 = $0.moved(dx: dx, dy: dy) } }
    }

    private func rotate() {
        commitText()
        history.apply { $0.rotateClockwise(currentSize: imageSize) }
    }

    private func undo() {
        step { $0.undo() }
    }

    private func redo() {
        step { $0.redo() }
    }

    /// A mark that comes back is selected, ready to be worked on again.
    private func step(_ move: (inout EditorHistory) -> Void) {
        let before = Set(document.annotations.map(\.id))
        move(&history)
        let returned = document.annotations.filter { !before.contains($0.id) }
        if returned.count == 1 { selectedID = returned[0].id }
        forgetMissingSelection()
    }

    private func forgetMissingSelection() {
        if selected == nil { selectedID = nil }
        if let selected {
            color = selected.color
            size = selected.size
        }
    }

    private func clearCrop() {
        history.apply { $0.crop = nil }
        rootFocused = true
    }

    private func begin(at point: CGPoint) {
        textValue = ""
        editingID = nil
        textPoint = point
        textFocused = true
    }

    private func edit(_ id: UUID) {
        guard let mark = document.annotations.first(where: { $0.id == id }),
            case .text(let string) = mark.kind
        else { return }
        selectedID = id
        color = mark.color
        size = mark.size
        textValue = string
        editingID = id
        textPoint = mark.start
        textFocused = true
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard textPoint == nil, EditorInteraction.isPlainKey(press.modifiers)
        else { return .ignored }

        let step = (press.modifiers.contains(.shift) ? 10 : 1) * unit
        switch press.key {
        case .leftArrow: nudge(dx: -step, dy: 0)
        case .rightArrow: nudge(dx: step, dy: 0)
        case .upArrow: nudge(dx: 0, dy: -step)
        case .downArrow: nudge(dx: 0, dy: step)
        case .delete, .deleteForward: deleteSelected()
        case .return:
            if let id = selectedID { edit(id) }
        default:
            let character = press.characters.lowercased()
            if let item = EditorTool.allCases.first(where: { key(for: $0) == character }) {
                select(item)
            } else if press.characters == "\u{7f}" {
                deleteSelected()
            } else if character == "x" {
                clearCrop()
            } else if character == "[" || character == "]" {
                setSize(MarkSize.stepped(from: size, by: character == "[" ? -1 : 1).scale)
            } else if let n = Int(character), (1...EditorColor.allCases.count).contains(n) {
                setColor(EditorColor.allCases[n - 1])
            } else {
                return .ignored
            }
        }
        return .handled
    }

    private func commitText() {
        guard let point = textPoint else { return }
        let value = textValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let replaced = editingID
        textPoint = nil
        editingID = nil
        textValue = ""
        rootFocused = true

        if let replaced {
            history.apply { document in
                if value.isEmpty {
                    document.annotations.removeAll { $0.id == replaced }
                } else {
                    EditorInteraction.change(replaced, in: &document) {
                        $0.kind = .text(value)
                        $0.color = color
                        $0.size = size
                    }
                }
            }
            forgetMissingSelection()
        } else if !value.isEmpty {
            var mark = Annotation(kind: .text(value), start: point, end: point, color: color)
            mark.size = size
            history.apply { $0.annotations.append(mark) }
            selectedID = mark.id
            clickedAgain = mark.id
        }
    }

    private func escape() {
        if textPoint != nil {
            textPoint = nil
            editingID = nil
            textValue = ""
            rootFocused = true
        } else if dragging != nil {
            dragging = nil
        } else if tool == .crop, document.crop != nil {
            clearCrop()
        } else if selectedID != nil {
            selectedID = nil
        } else {
            leave()
        }
    }

    /// Back to the library, asking first if there is something not saved.
    private func leave() {
        commitText()

        guard history.isModified else { return onClose() }

        askHowToSave("Save your changes?", orElse: ["Discard", "Keep editing"]) { choice in
            switch choice {
            case .copy: guard saveCopy() else { return }
            case .overwrite: guard overwrite() else { return }
            case .other(0): break
            case .other: return
            }
            onClose()
        }
    }

    private enum SaveChoice {
        case copy, overwrite
        /// One of the extra buttons, counted from the first of them.
        case other(Int)
    }

    /// The warning before anything is written. A copy is first, so that ↵ never
    /// overwrites; esc presses the last button.
    private func askHowToSave(
        _ title: String, orElse others: [String], then act: @escaping (SaveChoice) -> Void
    ) {
        guard let window = NSApp.keyWindow else { return }
        let extras = others.map {
            OlloDialog.Action(
                label: $0, symbol: $0 == "Discard" ? "trash" : "xmark",
                isDestructive: $0 == "Discard")
        }
        let dialog = OlloDialog(
            title: title,
            message: originalKept
                ? "Overwriting changes this screenshot. The untouched original is already in the Trash."
                : "Overwriting changes the original screenshot. The old version goes to the Trash.",
            actions: [
                .init(label: "Save a copy", symbol: "plus.square.on.square"),
                .init(
                    label: "Overwrite original", symbol: "square.and.arrow.down",
                    isDestructive: true),
            ] + extras,
            cancelIndex: 1 + others.count)

        dialog.ask(over: window) { pressed in
            rootFocused = true
            switch pressed {
            case 0: act(.copy)
            case 1: act(.overwrite)
            default: act(.other(pressed - 2))
            }
        }
    }

    /// ⌘S: asks whether to write onto the screenshot or beside it.
    private func save() {
        commitText()
        guard history.isModified else {
            status = "Nothing to save"
            return
        }

        askHowToSave("Save over the original?", orElse: ["Cancel"]) { choice in
            switch choice {
            case .copy: saveCopy()
            case .overwrite: overwrite()
            case .other: break
            }
        }
    }

    /// Writes the edits onto the screenshot itself. Only after the warning.
    @discardableResult
    private func overwrite() -> Bool {
        guard let image = EditorRenderer.render(base: base, document: document),
            EditorExport.overwrite(image, at: sourceURL, keepingOriginal: !originalKept)
        else {
            status = "Could not save"
            return false
        }
        originalKept = true
        saved(to: sourceURL, note: "Saved · the original is in the Trash")
        return true
    }

    /// Leaves the screenshot as it was and writes the edits beside it.
    @discardableResult
    private func saveCopy() -> Bool {
        commitText()
        let url = EditorExport.editedURL(for: sourceURL)
        guard let image = EditorRenderer.render(base: base, document: document),
            EditorRenderer.writePNG(image, to: url)
        else {
            status = "Could not save"
            return false
        }
        saved(to: url, note: "Saved \(url.lastPathComponent)")
        return true
    }

    private func saved(to url: URL, note: String) {
        history.markSaved()
        NotificationCenter.default.post(name: .olloScreenshotSaved, object: url)
        status = note
        GeneralUtils.generateToast(
            title: "Saved", message: url.lastPathComponent, thumbnailUrl: url, type: "success")
    }

    /// Covers the emails, keys and card numbers found in the picture, as one undo step.
    private func hideSecrets() {
        commitText()
        searching = true
        status = "Looking for secrets…"
        let picture = displayImage
        let turns = document.quarterTurns

        Task {
            let areas = await Task.detached(priority: .userInitiated) {
                try? SecretFinder.areas(in: picture)
            }.value
            searching = false

            // Turned meanwhile: the places no longer match.
            guard turns == document.quarterTurns, let areas else {
                status = "Could not look for secrets"
                return
            }
            guard !areas.isEmpty else {
                status = "No secrets found · check before sharing"
                return
            }

            history.apply { document in
                for area in areas {
                    document.annotations.append(
                        Annotation(
                            kind: .cover, start: area.origin,
                            end: CGPoint(x: area.maxX, y: area.maxY), color: color))
                }
            }
            status = "Covered \(areas.count) · check nothing is missed"
        }
    }

    /// Hands the AI the picture as it looks now, never the file underneath.
    private func sendToAI() {
        commitText()
        guard let image = EditorRenderer.render(base: base, document: document),
            GeneralUtils.sendToAI(image, name: sourceURL.lastPathComponent)
        else {
            status = "Could not send"
            return
        }
        status = "Ready for your AI · ask it to look at your Ollo screenshot"
    }

    private func copy() {
        commitText()
        guard let image = EditorRenderer.render(base: base, document: document) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))])
        status = "Copied"
    }
}
