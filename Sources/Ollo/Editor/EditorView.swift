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

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(active || prominent ? .white : .white.opacity(0.75))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                active || prominent ? Palette.accent : Palette.chip,
                in: RoundedRectangle(cornerRadius: Theme.smallRadius)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.smallRadius)
                    .strokeBorder(active || prominent ? Palette.accent : Theme.outline, lineWidth: 1))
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
    @State private var dragStart: CGPoint?
    @State private var dragEnd: CGPoint?
    @State private var selectedID: UUID?
    @State private var movingID: UUID?
    @State private var textPoint: CGPoint?
    @State private var textValue = ""
    @State private var status = ""
    @State private var discardArmed = false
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

    private func shortcut(_ keys: String, _ name: String) -> some View {
        HStack(spacing: 5) {
            Text(keys).foregroundStyle(.white.opacity(0.45))
            Text(name)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            ForEach(EditorTool.allCases, id: \.self) { item in
                Button { select(item) } label: {
                    shortcut(key(for: item).uppercased(), label(for: item))
                }
                .buttonStyle(ToolChip(active: tool == item))
            }

            HStack(spacing: 7) {
                ForEach(Array(EditorColor.allCases.enumerated()), id: \.element) { index, item in
                    Button { color = item } label: {
                        Circle()
                            .fill(Color(cgColor: item.cgColor))
                            .frame(width: 14, height: 14)
                            .overlay(
                                Circle().stroke(
                                    Palette.accent.opacity(color == item ? 1 : 0), lineWidth: 2
                                ).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .help("\(index + 1) \(item.rawValue)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Palette.chip, in: RoundedRectangle(cornerRadius: 8))

            Button { history.apply { $0.rotateClockwise(currentSize: imageSize) } } label: {
                shortcut("⌘R", "Rotate")
            }
            .buttonStyle(ToolChip())
            .keyboardShortcut("r", modifiers: .command)

            Button { history.undo() } label: { shortcut("⌘Z", "Undo") }
                .buttonStyle(ToolChip())
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!history.canUndo)
            Button { history.redo() } label: { shortcut("⇧⌘Z", "Redo") }
                .buttonStyle(ToolChip())
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!history.canRedo)

            Spacer()

            Button { copy() } label: { shortcut("⌘C", "Copy") }
                .buttonStyle(ToolChip())
                .keyboardShortcut("c", modifiers: .command)
            Button { save() } label: { shortcut("⌘S", "Save copy") }
                .buttonStyle(ToolChip(prominent: true))
                .keyboardShortcut("s", modifiers: .command)
        }
        .padding(.horizontal, 14)
        .padding(.top, 34)  // room for the window buttons
        .padding(.bottom, 10)
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Theme.success)
                .frame(width: 6, height: 6)
                .opacity(status.hasPrefix("Saved") || status == "Copied" ? 1 : 0)
            Text(status.isEmpty ? hint : status)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
            Spacer()
            Text("\(Int(imageSize.width)) × \(Int(imageSize.height))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.4))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .background(Theme.ink.opacity(0.82), in: Capsule())
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var hint: String {
        switch tool {
        case .rectangle: return "Drag to draw a box · drag a mark to move it · ⌫ deletes it"
        case .arrow: return "Drag to draw an arrow · drag a mark to move it · ⌫ deletes it"
        case .text: return "Click, type, ↵ · drag a label to move it"
        case .crop: return "Drag the area to keep · X clears the crop"
        }
    }

    // MARK: - Canvas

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

                if let textPoint {
                    TextField("Text", text: $textValue)
                        .textFieldStyle(.roundedBorder)
                        .focused($textFocused)
                        .frame(width: 220)
                        .offset(x: textPoint.x * k, y: textPoint.y * k)
                        .onSubmit { commitText() }
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .position(x: origin.x + w / 2, y: origin.y + h / 2)
        }
        .padding(10)
        .background(Theme.ink.opacity(0.94), in: RoundedRectangle(cornerRadius: Theme.radius))
        .padding(.horizontal, 14)
    }

    private func drag(scale k: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil {
                    let start = clamp(value.startLocation, scale: k)
                    movingID = mark(at: start, scale: k)
                    selectedID = movingID
                    dragStart = start
                }
                dragEnd = clamp(value.location, scale: k)
            }
            .onEnded { value in
                let start = clamp(value.startLocation, scale: k)
                let end = clamp(value.location, scale: k)
                dragStart = nil
                dragEnd = nil
                let distance = hypot(end.x - start.x, end.y - start.y)

                // The press was on an existing mark: move it instead of making a new one.
                if let id = movingID ?? mark(at: start, scale: k) {
                    movingID = nil
                    selectedID = id
                    if distance > 2 {
                        history.apply { document in
                            document.annotations = document.annotations.map {
                                $0.id == id ? $0.moved(dx: end.x - start.x, dy: end.y - start.y) : $0
                            }
                        }
                    }
                    return
                }

                switch tool {
                case .rectangle, .arrow:
                    guard distance > 4 else { return }
                    let kind: Annotation.Kind = tool == .rectangle ? .rectangle : .arrow
                    history.apply {
                        $0.annotations.append(Annotation(kind: kind, start: start, end: end, color: color))
                    }
                case .crop:
                    let rect = EditorRenderer.normalized(start, end)
                    guard rect.width > 8, rect.height > 8 else { return }
                    history.apply { $0.crop = rect }
                case .text:
                    textValue = ""
                    textPoint = start
                    textFocused = true
                }
            }
    }

    /// The topmost mark under `point` (image pixels). The crop tool ignores marks.
    private func mark(at point: CGPoint, scale k: CGFloat) -> UUID? {
        guard tool != .crop else { return nil }
        let fontSize = EditorRenderer.fontSize(unit: EditorRenderer.unit(for: imageSize))
        return document.annotations.last {
            $0.hit(point, tolerance: 8 / k, fontSize: fontSize)
        }?.id
    }

    private func clamp(_ p: CGPoint, scale k: CGFloat) -> CGPoint {
        CGPoint(
            x: min(max(p.x / k, 0), imageSize.width),
            y: min(max(p.y / k, 0), imageSize.height))
    }

    private func drawMarks(in context: inout GraphicsContext, scale k: CGFloat) {
        let unit = EditorRenderer.unit(for: imageSize)
        var marks = document.annotations
        if let id = movingID, let s = dragStart, let e = dragEnd {
            marks = marks.map { $0.id == id ? $0.moved(dx: e.x - s.x, dy: e.y - s.y) : $0 }
        } else if let s = dragStart, let e = dragEnd, tool == .rectangle || tool == .arrow {
            marks.append(Annotation(kind: tool == .rectangle ? .rectangle : .arrow, start: s, end: e, color: color))
        }
        let style = StrokeStyle(
            lineWidth: EditorRenderer.lineWidth(unit: unit) * k, lineCap: .round, lineJoin: .round)

        for mark in marks {
            let a = CGPoint(x: mark.start.x * k, y: mark.start.y * k)
            let b = CGPoint(x: mark.end.x * k, y: mark.end.y * k)
            let shade = Color(cgColor: mark.color.cgColor)
            switch mark.kind {
            case .rectangle:
                context.stroke(Path(EditorRenderer.normalized(a, b)), with: .color(shade), style: style)
            case .arrow:
                var line = Path()
                line.move(to: a)
                line.addLine(to: b)
                context.stroke(line, with: .color(shade), style: style)
                let head = EditorRenderer.arrowHead(from: mark.start, to: mark.end, unit: unit)
                    .map { CGPoint(x: $0.x * k, y: $0.y * k) }
                var barbs = Path()
                barbs.move(to: head[0])
                barbs.addLine(to: head[1])
                barbs.addLine(to: head[2])
                context.stroke(barbs, with: .color(shade), style: style)
            case .text(let string):
                let text = Text(string)
                    .font(.system(size: EditorRenderer.fontSize(unit: unit) * k, weight: .bold))
                    .foregroundColor(shade)
                context.draw(text, at: a, anchor: .topLeading)
            }
        }

        // A dot at each end shows which mark ⌫ will remove.
        if let chosen = marks.first(where: { $0.id == selectedID }) {
            for p in [chosen.start, chosen.end] {
                let dot = CGRect(x: p.x * k - 4, y: p.y * k - 4, width: 8, height: 8)
                context.fill(Path(ellipseIn: dot), with: .color(.white))
                context.stroke(Path(ellipseIn: dot), with: .color(Palette.accent), lineWidth: 1.5)
            }
        }

        // Dim what the crop will remove.
        var area: CGRect? = document.crop
        if tool == .crop, let s = dragStart, let e = dragEnd { area = EditorRenderer.normalized(s, e) }
        if let area {
            let r = CGRect(x: area.minX * k, y: area.minY * k, width: area.width * k, height: area.height * k)
            var dim = Path(CGRect(x: 0, y: 0, width: imageSize.width * k, height: imageSize.height * k))
            dim.addRect(r)
            context.fill(dim, with: .color(.black.opacity(0.55)), style: FillStyle(eoFill: true))
            context.stroke(Path(r), with: .color(.white), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
    }

    // MARK: - Actions

    private func label(for tool: EditorTool) -> String {
        switch tool {
        case .rectangle: return "Box"
        case .arrow: return "Arrow"
        case .text: return "Text"
        case .crop: return "Crop"
        }
    }

    private func key(for tool: EditorTool) -> String {
        switch tool {
        case .rectangle: return "r"
        case .arrow: return "a"
        case .text: return "t"
        case .crop: return "c"
        }
    }

    private func select(_ item: EditorTool) {
        commitText()
        tool = item
        discardArmed = false
        rootFocused = true
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard textPoint == nil, press.modifiers.isEmpty else { return .ignored }
        let character = press.characters.lowercased()
        if let item = EditorTool.allCases.first(where: { key(for: $0) == character }) {
            select(item)
            return .handled
        }
        if press.key == .delete || press.characters == "\u{7f}", let id = selectedID {
            history.apply { $0.annotations.removeAll { $0.id == id } }
            selectedID = nil
            return .handled
        }
        if character == "x" {
            history.apply { $0.crop = nil }
            return .handled
        }
        if let n = Int(character), (1...EditorColor.allCases.count).contains(n) {
            color = EditorColor.allCases[n - 1]
            return .handled
        }
        return .ignored
    }

    private func commitText() {
        guard let point = textPoint else { return }
        let value = textValue.trimmingCharacters(in: .whitespacesAndNewlines)
        textPoint = nil
        textValue = ""
        rootFocused = true
        guard !value.isEmpty else { return }
        history.apply {
            $0.annotations.append(Annotation(kind: .text(value), start: point, end: point, color: color))
        }
    }

    private func escape() {
        if textPoint != nil {
            textPoint = nil
            textValue = ""
            rootFocused = true
        } else if dragStart != nil {
            movingID = nil
            dragStart = nil
            dragEnd = nil
        } else if history.isModified && !discardArmed {
            discardArmed = true
            status = "Unsaved changes · Esc again to discard, ⌘S to save"
        } else {
            onClose()
        }
    }

    private func save() {
        commitText()
        guard let image = EditorRenderer.render(base: base, document: document) else {
            status = "Could not render"
            return
        }
        let url = EditorExport.editedURL(for: sourceURL)
        guard EditorRenderer.writePNG(image, to: url) else {
            status = "Could not save"
            return
        }
        history.markSaved()
        NotificationCenter.default.post(name: .olloScreenshotSaved, object: url)
        discardArmed = false
        status = "Saved \(url.lastPathComponent)"
        GeneralUtils.generateToast(
            title: "Saved edited copy", message: url.lastPathComponent, thumbnailUrl: url, type: "success")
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
