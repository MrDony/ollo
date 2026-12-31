import AppKit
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

    private let client = ClientIdentity(displayName: "x", key: "/x", reportedName: nil)

    @MainActor private func key(_ code: UInt16) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false,
            keyCode: code)!
    }

    @Test @MainActor func aPermissionRequestStartsOnDeny() {
        let dialog = ConsentCoordinator.dialog(client: client, summary: "s")

        #expect(ConsentCoordinator.choices(for: client) == [.allowOnce, .always, .deny])
        #expect(dialog.initialSelection == 2 && dialog.cancelIndex == 2)
        #expect(dialog.armingDelay >= 1)
    }

    @Test @MainActor func aReturnAlreadyOnItsWayDoesNotAnswer() async throws {
        var answers: [Int] = []
        let panel = OlloDialogPanel(
            dialog: ConsentCoordinator.dialog(client: client, summary: "s")
        ) { answers.append($0) }
        panel.arm()

        panel.sendEvent(key(36))  // return
        panel.sendEvent(key(53))  // esc
        #expect(answers.isEmpty)

        try await Task.sleep(nanoseconds: 1_300_000_000)
        #expect(panel.isArmed)
        panel.sendEvent(key(36))
        #expect(answers == [2], "and Return then means Deny")
    }

    @Test @MainActor func whatCannotBeRememberedIsNotOfferedAlways() {
        var piped = client
        piped.canRemember = false

        #expect(ConsentCoordinator.choices(for: piped) == [.allowOnce, .deny])
        #expect(ConsentCoordinator.dialog(client: piped, summary: "s").actions.count == 2)
    }
}
