import AppKit

/// Ollo's icon in the menu bar: shows that it is running and gives a way in (and out)
/// without knowing any shortcut.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    var open: () -> Void = {}
    var capture: () -> Void = {}
    var openLibrary: () -> Void = {}
    var openSettings: () -> Void = {}

    private var item: NSStatusItem?

    func setVisible(_ visible: Bool) {
        guard visible else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }

        guard item == nil else { return }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.haloGlyph()

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.item = item
    }

    /// The app icon's ring as a flat shape; as a template it follows the menu bar's colour.
    private static func haloGlyph() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let tilt = NSAffineTransform()
            tilt.translateX(by: 9, yBy: 9)
            tilt.rotate(byDegrees: -8)
            tilt.concat()

            let ring = NSBezierPath(ovalIn: NSRect(x: -6.5, y: -8, width: 13, height: 16))
            ring.appendOval(in: NSRect(x: -2.2, y: -4.6, width: 6, height: 9.6))
            ring.windingRule = .evenOdd
            NSColor.black.setFill()
            ring.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Ollo"
        return image
    }

    /// Rebuilt on every opening, so it always shows the current shortcuts.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let strings = AppConfig.shared.menuBar

        menu.removeAllItems()
        menu.addItem(entry(strings.open, #selector(openChosen), shortcut: .openOllo))
        menu.addItem(entry(strings.capture, #selector(captureChosen), shortcut: .captureScreen))
        menu.addItem(.separator())
        menu.addItem(entry(strings.library, #selector(libraryChosen)))
        menu.addItem(entry(strings.settings, #selector(settingsChosen)))
        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: strings.quit, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        menu.addItem(quit)
    }

    private func entry(
        _ title: String, _ action: Selector, shortcut: ShortcutAction? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self

        guard let shortcut else { return item }

        let keys = SettingsStore.shared.shortcut(for: shortcut)
        var mask: NSEvent.ModifierFlags = []
        if keys.modifiers.contains(.command) { mask.insert(.command) }
        if keys.modifiers.contains(.shift) { mask.insert(.shift) }
        if keys.modifiers.contains(.option) { mask.insert(.option) }
        if keys.modifiers.contains(.control) { mask.insert(.control) }

        // Keys without a single character (arrows, F-keys) are left unlabelled.
        if keys.key == "Space" {
            item.keyEquivalent = " "
        } else if keys.key.count == 1 {
            item.keyEquivalent = keys.key.lowercased()
        }
        item.keyEquivalentModifierMask = mask

        return item
    }

    @objc private func openChosen() { open() }
    @objc private func captureChosen() { capture() }
    @objc private func libraryChosen() { openLibrary() }
    @objc private func settingsChosen() { openSettings() }
}
