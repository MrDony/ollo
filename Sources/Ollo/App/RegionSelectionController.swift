// Sources/Ollo/App/RegionSelectionController.swift
import AppKit

/// Owns one region-selection session: a borderless overlay window covering a
/// single display. Drag to draw a selection, Return or the Capture button to
/// confirm, Escape or the Cancel button to abort.
@MainActor
final class RegionSelectionController {
    private var window: RegionOverlayWindow?
    private var screen: NSScreen?
    private var completion: ((RegionSelection?) -> Void)?

    var isActive: Bool { window != nil }

    /// `completion` receives the confirmed selection, or nil if cancelled.
    func begin(on screen: NSScreen, completion: @escaping (RegionSelection?) -> Void) {
        guard window == nil else { return }

        self.screen = screen
        self.completion = completion

        let overlay = RegionOverlayWindow(screen: screen)
        overlay.onCancel = { [weak self] in
            self?.finish(with: nil)
        }
        overlay.onCommit = { [weak self] globalRect in
            self?.commit(globalRect)
        }

        window = overlay
        overlay.makeKeyAndOrderFront(nil)

        print(
            "Ollo (RegionSelectionController.swift): overlay shown on \(screen.localizedName) frame=\(screen.frame)"
        )
    }

    func cancel() {
        finish(with: nil)
    }

    private func commit(_ globalRect: CGRect) {
        guard
            let screen,
            let displayID = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? CGDirectDisplayID
        else {
            finish(with: nil)
            return
        }

        finish(
            with: RegionSelection(
                displayID: displayID,
                displayFrame: screen.frame,
                selectionRect: globalRect
            )
        )
    }

    private func finish(with selection: RegionSelection?) {
        guard let overlay = window else { return }

        overlay.orderOut(nil)
        window = nil
        screen = nil

        let callback = completion
        completion = nil
        callback?(selection)
    }
}

@MainActor
private final class RegionOverlayWindow: NSPanel {
    var onCancel: (() -> Void)?
    /// Receives the confirmed rectangle in AppKit global screen coordinates.
    var onCommit: ((CGRect) -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(screen: NSScreen) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        // macOS lets clicks fall through fully transparent pixels, which would include the
        // inside of the selection. Saying this explicitly keeps them in the overlay.
        ignoresMouseEvents = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        // Frame is set explicitly in global screen coordinates.
        setFrame(screen.frame, display: false)

        let view = RegionOverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.onCancel = { [weak self] in self?.onCancel?() }
        view.onCommit = { [weak self] viewRect in
            guard let self else { return }
            // The view fills the window, so view -> screen is a pure translation.
            self.onCommit?(viewRect.offsetBy(dx: self.frame.minX, dy: self.frame.minY))
        }
        contentView = view
        makeFirstResponder(view)
    }
}

@MainActor
private final class RegionOverlayView: NSView {
    var onCancel: (() -> Void)?
    /// Receives the confirmed rectangle in view coordinates.
    var onCommit: ((CGRect) -> Void)?

    /// In view coordinates (bottom-left origin, same orientation as AppKit screen space).
    private var selection: CGRect?
    private var dragStart: CGPoint?
    /// Set while an existing selection is being moved or resized.
    private var grab: SelectionGeometry.Grab?
    private var grabbedRect = CGRect.zero
    private var didCommit = false

    private let accent = NSColor(red: 0.635, green: 0.294, blue: 0.941, alpha: 1)
    private let highlight = NSColor(red: 0.812, green: 0.639, blue: 1, alpha: 1)
    private let actionBar = NSStackView()

    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureActionBar()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    // MARK: - Action bar

    private func configureActionBar() {
        let settings = AppConfig.shared.region

        let cancel = OverlayButton(
            title: settings.cancelButton,
            style: .secondary,
            target: self,
            action: #selector(cancelPressed)
        )
        cancel.keyEquivalent = "\u{1b}"

        let capture = OverlayButton(
            title: settings.captureButton,
            style: .primary,
            target: self,
            action: #selector(capturePressed)
        )
        // Return triggers Capture while the bar is visible.
        capture.keyEquivalent = "\r"

        actionBar.orientation = .horizontal
        actionBar.spacing = 8
        actionBar.setViews([cancel, capture], in: .leading)
        actionBar.isHidden = true
        addSubview(actionBar)
    }

    @objc private func cancelPressed() {
        onCancel?()
    }

    @objc private func capturePressed() {
        commit()
    }

    private func commit() {
        guard !didCommit, let selection, SelectionGeometry.isLargeEnough(selection) else {
            return
        }

        didCommit = true
        onCommit?(selection)
    }

    private func positionActionBar(for rect: CGRect) {
        actionBar.layoutSubtreeIfNeeded()
        let size = actionBar.fittingSize

        // Below the bottom-right corner, or inside it when there is no room below.
        let belowY = rect.minY - size.height - 8
        let y = belowY >= bounds.minY + 4 ? belowY : rect.minY + 8
        let x = min(max(rect.maxX - size.width, bounds.minX + 4), bounds.maxX - size.width - 4)

        actionBar.setFrameOrigin(CGPoint(x: x, y: y))
        actionBar.setFrameSize(size)
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        dragStart = point

        // On the selection: adjust it. Anywhere else: start again.
        if let selection, let hit = SelectionGeometry.grab(at: point, in: selection) {
            grab = hit
            grabbedRect = selection
        } else {
            grab = nil
            selection = nil
        }

        actionBar.isHidden = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }

        let current = convert(event.locationInWindow, from: nil)

        switch grab {
        case .move:
            selection = SelectionGeometry.moved(
                grabbedRect, dx: current.x - dragStart.x, dy: current.y - dragStart.y, within: bounds)
        case .resize(let edges):
            selection = SelectionGeometry.resized(grabbedRect, edges: edges, to: current, within: bounds)
        case nil:
            selection = SelectionGeometry.rect(from: dragStart, to: current, within: bounds)
        }

        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
        grab = nil
        settleSelection()
    }

    /// Shows the buttons under a usable selection and drops an unusable one.
    private func settleSelection() {
        // A click, or a drag too small to be intentional, clears the selection.
        if let selection, SelectionGeometry.isLargeEnough(selection) {
            positionActionBar(for: selection)
            actionBar.isHidden = false
        } else {
            selection = nil
            actionBar.isHidden = true
        }

        needsDisplay = true
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53:  // Escape
            onCancel?()
        case 36, 76:  // Return, keypad Enter
            commit()
        case 123: nudge(dx: -1, dy: 0, event)
        case 124: nudge(dx: 1, dy: 0, event)
        case 125: nudge(dx: 0, dy: -1, event)
        case 126: nudge(dx: 0, dy: 1, event)
        default:
            super.keyDown(with: event)
        }
    }

    /// Arrows move the selection (⇧ for 10 points); with ⌥ they change its size instead.
    private func nudge(dx: CGFloat, dy: CGFloat, _ event: NSEvent) {
        guard let current = selection else { return }

        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1

        if event.modifierFlags.contains(.option) {
            // → widens, ↓ makes it taller; the top-left corner stays put.
            var edges: SelectionGeometry.Edges = []
            var corner = CGPoint(x: current.maxX, y: current.minY)
            if dx != 0 {
                edges = .right
                corner.x = max(current.minX + SelectionGeometry.minimumDragSize, current.maxX + dx * step)
            } else {
                edges = .bottom
                corner.y = min(current.maxY - SelectionGeometry.minimumDragSize, current.minY + dy * step)
            }
            selection = SelectionGeometry.resized(current, edges: edges, to: corner, within: bounds)
        } else {
            selection = SelectionGeometry.moved(current, dx: dx * step, dy: dy * step, within: bounds)
        }

        settleSelection()
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        // Dim everything except the selection.
        let dim = NSBezierPath(rect: bounds)
        if let selection {
            dim.appendRect(selection)
            dim.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.35).setFill()
        dim.fill()

        if let selection {
            // Invisible, but not fully transparent, so the window still receives clicks here.
            NSColor.black.withAlphaComponent(0.01).setFill()
            selection.fill(using: .sourceOver)
        }

        if let selection, !selection.isEmpty {
            drawBorder(around: selection)
            drawSizeLabel(for: selection)
        } else if dragStart == nil {
            drawHint()
        }
    }

    private func drawBorder(around rect: CGRect) {
        let path = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
        path.lineWidth = 1.5
        accent.setStroke()
        path.stroke()

        // Viewfinder corners and edge dots: the selection can still be adjusted.
        let arm = min(18, rect.width / 3, rect.height / 3)
        let corners = NSBezierPath()
        corners.lineWidth = 4
        corners.lineCapStyle = .round
        corners.lineJoinStyle = .round

        for (x, dx) in [(rect.minX, 1.0), (rect.maxX, -1.0)] {
            for (y, dy) in [(rect.minY, 1.0), (rect.maxY, -1.0)] {
                corners.move(to: NSPoint(x: x + dx * arm, y: y))
                corners.line(to: NSPoint(x: x, y: y))
                corners.line(to: NSPoint(x: x, y: y + dy * arm))
            }
        }

        highlight.setStroke()
        corners.stroke()

        NSColor.white.setFill()
        for point in [
            NSPoint(x: rect.midX, y: rect.minY), NSPoint(x: rect.midX, y: rect.maxY),
            NSPoint(x: rect.minX, y: rect.midY), NSPoint(x: rect.maxX, y: rect.midY),
        ] {
            NSBezierPath(ovalIn: NSRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)).fill()
        }
    }

    private func drawSizeLabel(for rect: CGRect) {
        let text = "\(Int(rect.width)) × \(Int(rect.height))" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let textSize = text.size(withAttributes: attributes)
        let label = CGSize(width: textSize.width + 14, height: textSize.height + 6)

        // Above the top-left corner, or inside it when there is no room above.
        let aboveY = rect.maxY + 6
        let originY = aboveY + label.height <= bounds.maxY ? aboveY : rect.maxY - label.height - 6
        let originX = min(max(rect.minX, bounds.minX), bounds.maxX - label.width)
        let labelRect = CGRect(x: originX, y: originY, width: label.width, height: label.height)

        NSColor(red: 0.051, green: 0.027, blue: 0.082, alpha: 0.92).setFill()
        NSBezierPath(roundedRect: labelRect, xRadius: 6, yRadius: 6).fill()

        text.draw(
            at: NSPoint(x: labelRect.minX + 7, y: labelRect.minY + 3),
            withAttributes: attributes
        )
    }

    private func drawHint() {
        let text = AppConfig.shared.region.hint as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.85),
        ]
        let size = text.size(withAttributes: attributes)
        let pill = NSRect(
            x: bounds.midX - size.width / 2 - 18, y: bounds.midY - size.height / 2 - 9,
            width: size.width + 36, height: size.height + 18)
        NSColor(red: 0.051, green: 0.027, blue: 0.082, alpha: 0.88).setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        text.draw(
            at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
            withAttributes: attributes
        )
    }
}

/// Buttons in Ollo's own look: dark pill for secondary actions, violet for the primary one.
@MainActor
private final class OverlayButton: NSButton {
    enum Style {
        case primary
        case secondary
    }

    private let style: Style

    init(title: String, style: Style, target: AnyObject?, action: Selector?) {
        self.style = style
        super.init(frame: .zero)

        self.title = title
        self.target = target
        self.action = action

        isBordered = false
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1

        attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: NSColor.white.withAlphaComponent(style == .primary ? 1 : 0.85),
            ]
        )

        applyColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: super.intrinsicContentSize.width + 28, height: 30)
    }

    override var isHighlighted: Bool {
        didSet { applyColors() }
    }

    private func applyColors() {
        let fill: NSColor
        let border: NSColor

        switch style {
        case .primary:
            fill = NSColor(red: 0.635, green: 0.294, blue: 0.941, alpha: isHighlighted ? 0.75 : 1)
            border = NSColor(red: 0.812, green: 0.639, blue: 1, alpha: 0.9)
        case .secondary:
            fill = NSColor(red: 0.051, green: 0.027, blue: 0.082, alpha: isHighlighted ? 0.95 : 0.85)
            border = NSColor.white.withAlphaComponent(isHighlighted ? 0.2 : 0.12)
        }

        layer?.backgroundColor = fill.cgColor
        layer?.borderColor = border.cgColor
    }
}
