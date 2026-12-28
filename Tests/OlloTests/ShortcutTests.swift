import Foundation
import Testing

@testable import Ollo

@Suite("Configurable shortcuts")
struct ShortcutTests {
    private func store() -> SettingsStore {
        let name = "ollo.tests.shortcuts.\(UUID().uuidString)"
        return SettingsStore(defaults: UserDefaults(suiteName: name)!)
    }

    @Test("Defaults are ⌥Space and ⇧⌘1")
    func defaults() {
        let store = store()
        #expect(store.shortcut(for: .openOllo).display == "⌥Space")
        #expect(store.shortcut(for: .captureScreen).display == "⇧⌘1")
    }

    @Test("A chosen shortcut is remembered, and can go back to the default")
    func saving() {
        let store = store()
        let chosen = Shortcut(keyCode: 40, modifiers: [.control, .option], key: "K")

        store.setShortcut(chosen, for: .openOllo)
        #expect(store.shortcut(for: .openOllo) == chosen)
        #expect(chosen.display == "⌃⌥K")

        store.setShortcut(ShortcutAction.openOllo.defaultShortcut, for: .openOllo)
        #expect(store.shortcut(for: .openOllo) == ShortcutAction.openOllo.defaultShortcut)
    }

    @Test(
        "Typing and everyday commands cannot be taken over",
        arguments: [
            (Shortcut.Modifiers([]), "K", false),
            (Shortcut.Modifiers.shift, "K", false),
            (Shortcut.Modifiers.command, "C", false),
            (Shortcut.Modifiers.command, "Space", true),
            (Shortcut.Modifiers([.command, .shift]), "2", true),
            (Shortcut.Modifiers.option, "K", true),
            (Shortcut.Modifiers.control, "Space", true),
            (Shortcut.Modifiers([]), "F5", true),
            (Shortcut.Modifiers([]), "F", false),
        ])
    func safety(modifiers: Shortcut.Modifiers, key: String, allowed: Bool) {
        let shortcut = Shortcut(keyCode: 0, modifiers: modifiers, key: key)
        #expect(shortcut.isSafeGlobally == allowed)
    }

    @Test("Two actions cannot share a shortcut")
    func clash() {
        let store = store()
        let capture = store.shortcut(for: .captureScreen)

        #expect(store.problem(with: capture, for: .openOllo) == .alreadyUsed)
        #expect(store.problem(with: capture, for: .captureScreen) == nil)
    }

    @Test("The menu bar icon is on unless switched off")
    func menuBar() {
        let store = store()
        #expect(store.showsMenuBarIcon)

        store.showsMenuBarIcon = false
        #expect(!store.showsMenuBarIcon)
    }
}
