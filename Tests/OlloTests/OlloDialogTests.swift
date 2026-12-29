import Testing

@testable import Ollo

@Suite struct OlloDialogTests {
    @Test func theCursorGoesRound() {
        #expect(OlloDialog.index(from: 0, moving: -1, count: 3) == 2)
        #expect(OlloDialog.index(from: 2, moving: 1, count: 3) == 0)
    }

    @Test func keys() {
        #expect(OlloDialog.Key(keyCode: 36) == .press)
        #expect(OlloDialog.Key(keyCode: 53) == .cancel)
        #expect(OlloDialog.Key(keyCode: 125) == .move(1))
        #expect(OlloDialog.Key(keyCode: 0) == nil)
    }

    @Test @MainActor func escDeniesAPermissionRequest() {
        #expect(ConsentCoordinator.choices[2] == .deny)
        #expect(ConsentCoordinator.choices[0] == .allowOnce)
    }
}
