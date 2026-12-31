import AppKit
import Foundation
import Testing

@testable import Ollo

private func grey(width: Int = 400, height: Int = 300) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

/// Red, green and blue at a point measured from the top left.
private func colour(_ image: CGImage, _ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
    let c = NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y)!
    return (Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
}

@Suite("Steps and highlighter")
struct StepAndHighlightTests {
    private func click(_ document: inout EditorDocument, at point: CGPoint) -> UUID? {
        EditorInteraction.apply(
            .draw, from: point, to: point, to: &document, tool: .step, color: .red, size: 1,
            bounds: CGRect(x: 0, y: 0, width: 400, height: 300), unit: 1, minimumDrag: 4)
    }

    @Test func clicksNumberThemselvesAndDeletingRenumbers() {
        var document = EditorDocument()
        let first = click(&document, at: CGPoint(x: 50, y: 50))!
        let second = click(&document, at: CGPoint(x: 150, y: 50))!
        let third = click(&document, at: CGPoint(x: 250, y: 50))!
        #expect([first, second, third].map { document.stepNumber(of: $0) } == [1, 2, 3])

        document.annotations.removeAll { $0.id == second }

        #expect(document.stepNumber(of: third) == 2)
    }

    @Test func aStepIsSavedWhereItWasClicked() throws {
        var document = EditorDocument()
        _ = click(&document, at: CGPoint(x: 100, y: 60))

        let saved = try #require(EditorRenderer.render(base: grey(), document: document))

        // Red disc just inside its edge, untouched outside, and not mirrored to the bottom.
        let inside = colour(saved, 89, 60)
        #expect(inside.r > 180 && inside.g < 100)
        #expect(colour(saved, 130, 60).r < 140)
        #expect(colour(saved, 100, 240).r < 140)
    }

    @Test func aHighlightTintsWithoutHiding() throws {
        var document = EditorDocument()
        document.annotations = [
            Annotation(
                kind: .highlight, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 200, y: 80),
                color: .yellow)
        ]

        let saved = try #require(EditorRenderer.render(base: grey(), document: document))

        let inside = colour(saved, 100, 50)
        #expect(inside.r > 150 && inside.b < 110, "tinted: \(inside)")
        #expect(inside.r < 230, "what is underneath still shows")
        #expect(abs(colour(saved, 300, 200).r - 127) < 6)
    }
}

@Suite("Repeat and delay")
struct RepeatAndDelayTests {
    private func store() -> (SettingsStore, String) {
        let suite = "ollo-tests-\(UUID().uuidString)"
        return (SettingsStore(defaults: UserDefaults(suiteName: suite)!), suite)
    }

    @Test func theLastAreaAndTheDelayAreRemembered() {
        let (store, suite) = store()
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        #expect(store.lastRegion == nil && !store.delayEnabled)

        let area = LastRegion(displayID: 3, rect: CGRect(x: 10, y: 20, width: 300, height: 200))
        store.lastRegion = area
        store.delayEnabled = true

        #expect(store.lastRegion == area && store.delayEnabled)
    }

    @Test @MainActor func theCountdownCountsDown() async {
        var ticks: [Int] = []
        await CaptureDelay.countdown(from: 3, tick: { ticks.append($0) }, sleep: {})
        #expect(ticks == [3, 2, 1])
    }

    @Test func theNewShortcutClashesWithNothing() {
        let defaults = ShortcutAction.allCases.map(\.defaultShortcut)
        #expect(Set(defaults.map { "\($0.keyCode)-\($0.modifiers.rawValue)" }).count == 3)
        #expect(ShortcutAction.repeatArea.defaultShortcut.isSafeGlobally)
        #expect(ShortcutAction.repeatArea.defaultShortcut.display == "⇧⌘2")
    }
}
