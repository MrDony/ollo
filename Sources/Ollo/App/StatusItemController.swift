import AppKit

/// Ollo's icon in the menu bar: shows that it is running and gives a way in (and out)
/// without knowing any shortcut.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    var open: () -> Void = {}
    var capture: () -> Void = {}
    var repeatArea: () -> Void = {}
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
        item.button?.image = HaloGlyph.image(side: 18)

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.item = item
    }

    /// Rebuilt on every opening, so it always shows the current shortcuts.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let strings = AppConfig.shared.menuBar

        menu.removeAllItems()
        menu.addItem(entry(strings.open, #selector(openChosen), "macwindow", shortcut: .openOllo))
        menu.addItem(
            entry(strings.capture, #selector(captureChosen), "camera.viewfinder", shortcut: .captureScreen))
        menu.addItem(
            entry(strings.repeatArea, #selector(repeatChosen), "viewfinder", shortcut: .repeatArea))
        menu.addItem(.separator())
        menu.addItem(entry(strings.library, #selector(libraryChosen), "photo.on.rectangle"))
        menu.addItem(entry(strings.settings, #selector(settingsChosen), "gearshape"))
        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: strings.quit, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        menu.addItem(quit)
    }

    private func entry(
        _ title: String, _ action: Selector, _ symbol: String, shortcut: ShortcutAction? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)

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
    @objc private func repeatChosen() { repeatArea() }
    @objc private func libraryChosen() { openLibrary() }
    @objc private func settingsChosen() { openSettings() }
}
