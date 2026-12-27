import Testing

@testable import Ollo

@Suite("AppConfig")
struct AppConfigTests {
    @Test("Bundled app.json decodes with the expected storage and shortcut settings")
    func bundledConfigDecodes() {
        let config = AppConfig.shared

        #expect(config.app.name == "Ollo")
        #expect(config.storage.directoryName == "Screenshots")
        #expect(config.storage.imageExtension == "png")
        #expect(config.shortcuts.showOlloKey == "space")
        #expect(config.shortcuts.showOlloModifiers == ["option"])
        #expect(config.shortcuts.captureScreenKey == "1")
        #expect(Set(config.shortcuts.modifierKeys) == ["command", "shift"])
    }

    @Test("Every capture action has a unique shortcut digit")
    func captureActionShortcutsAreUnique() {
        let shortcuts = CaptureAction.allCases.map(\.shortcut)
        #expect(Set(shortcuts).count == shortcuts.count)
    }
}
