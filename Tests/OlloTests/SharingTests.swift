import AppKit
import Foundation
import ImageIO
import Testing

@testable import Ollo

/// A white picture with lines of black text on it.
private func page(_ lines: [String]) -> CGImage {
    let width = 1200, height = 80 * lines.count + 80
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(.white)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    for (index, line) in lines.enumerated() {
        (line as NSString).draw(
            at: NSPoint(x: 40, y: height - 80 * (index + 1)),
            withAttributes: [.font: NSFont.systemFont(ofSize: 34), .foregroundColor: NSColor.black])
    }
    NSGraphicsContext.restoreGraphicsState()
    return context.makeImage()!
}

/// The colours found inside `area` (origin top-left), as one brightness each.
private func shades(_ image: CGImage, in area: CGRect) -> [Int] {
    let rep = NSBitmapImageRep(cgImage: image.cropping(to: area)!)
    var found: [Int] = []
    for x in stride(from: 0, to: rep.pixelsWide, by: 3) {
        for y in stride(from: 0, to: rep.pixelsHigh, by: 3) {
            let color = rep.colorAt(x: x, y: y)!
            found.append(Int((color.redComponent + color.greenComponent + color.blueComponent) * 85))
        }
    }
    return found
}

@Suite("Secrets")
struct SecretTests {
    private func hidden(_ line: String) -> [String] {
        SecretDetector.ranges(in: line).map { String(line[$0]) }
    }

    @Test func findsTheUsualOnes() {
        #expect(hidden("mail me at sam.doe+x@example.co.uk today") == ["sam.doe+x@example.co.uk"])
        #expect(hidden("key sk-proj-abcdefghijklmnop1234") == ["sk-proj-abcdefghijklmnop1234"])
        #expect(hidden("AKIAIOSFODNN7EXAMPLE") == ["AKIAIOSFODNN7EXAMPLE"])
        #expect(hidden("password: hunter22") == ["hunter22"], "the value, not the label")
        #expect(hidden("API_KEY=\"abc123def\"") == ["abc123def"])
        #expect(hidden("card 4111 1111 1111 1111 exp") == ["4111 1111 1111 1111"])
    }

    @Test func leavesOrdinaryTextAlone() {
        for line in [
            "Meeting at 3pm in room 204", "order 1234 5678 9012 3456", "Enter your password",
            "/Users/me/Documents/notes.txt", "version 1.2.3 of the app",
        ] {
            #expect(hidden(line).isEmpty, "\(line)")
        }
    }

    @Test func coversWhatItReadsInAPictureAndNothingElse() throws {
        let image = page(["Hello from the team", "Contact: sam.doe@example.com", "See you Friday"])

        let areas = try SecretFinder.areas(in: image)

        #expect(areas.count == 1)
        let area = try #require(areas.first)
        // The second of the three lines, to the right of its label.
        #expect(area.midY > 80 && area.midY < 180, "\(area)")
        #expect(area.minX > 150, "the word Contact stays: \(area)")

        var document = EditorDocument()
        document.annotations = [
            Annotation(
                kind: .cover, start: area.origin, end: CGPoint(x: area.maxX, y: area.maxY),
                color: .red)
        ]
        let saved = try #require(EditorRenderer.render(base: image, document: document))

        #expect(Set(shades(saved, in: area.insetBy(dx: 2, dy: 2).integral)).count == 1)
        #expect(try SecretFinder.areas(in: saved).isEmpty, "nothing left to read")
    }

    @Test func blurLeavesOnlyAFewBlocksWhereItWasPut() throws {
        let image = page(["Contact: sam.doe@example.com"])
        let area = CGRect(x: 190, y: 30, width: 460, height: 60)
        var document = EditorDocument()
        document.annotations = [
            Annotation(
                kind: .blur, start: area.origin, end: CGPoint(x: area.maxX, y: area.maxY),
                color: .red)
        ]

        let saved = try #require(EditorRenderer.render(base: image, document: document))

        #expect(Set(shades(saved, in: area)).count <= 40)
        #expect(Set(shades(image, in: area)).count > Set(shades(saved, in: area)).count)
        // Outside the blur the picture is untouched, and it did not land upside down elsewhere.
        let below = CGRect(x: 0, y: 100, width: 1200, height: 60)
        #expect(shades(saved, in: below) == shades(image, in: below))
        #expect(try SecretFinder.areas(in: saved).isEmpty)
    }

    @Test func aMarkThatHidesIsGrabbedAnywhereInside() {
        let mark = Annotation(
            kind: .cover, start: .zero, end: CGPoint(x: 100, y: 50), color: .red)
        #expect(mark.hit(CGPoint(x: 50, y: 25), tolerance: 4, unit: 1))
        #expect(!mark.hit(CGPoint(x: 200, y: 25), tolerance: 4, unit: 1))
    }
}

@Suite("Send to AI")
struct SendToAITests {
    private func slot() -> (SharedScreenshot, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ollo-shared-\(UUID().uuidString).png")
        return (SharedScreenshot(fileURL: url), url)
    }

    @Test func itIsOfferedForTenMinutesAsAPrivateFile() throws {
        let (slot, url) = slot()
        let start = Date()
        #expect(slot.current() == nil)

        #expect(slot.share(page(["a"]), at: start))
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)

        #expect(attributes[.posixPermissions] as? Int == 0o600)
        #expect(slot.current(at: start.addingTimeInterval(599)) == url)
        #expect(slot.current(at: start.addingTimeInterval(601)) == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path), "and then deleted")
    }

    @Test func theFileGoesOnTimeEvenIfNothingAsks() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ollo-shared-\(UUID().uuidString).png")
        let slot = SharedScreenshot(fileURL: url, lifetime: 0.3)
        slot.share(page(["a"]))
        #expect(FileManager.default.fileExists(atPath: url.path))

        try await Task.sleep(nanoseconds: 900_000_000)

        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    private func response(
        _ shared: URL?, consent: ConsentOutcome = .allowed
    ) async throws -> AgentResponse {
        let gate = FakeConsent()
        gate.outcome = consent
        var service = makeService(backend: FakeBackend(), consent: gate)
        service.sharedScreenshot = { shared }
        return try await send(service, #"{"command":"shared","inline":true,"max_dimension":300}"#)
    }

    @Test func theAIGetsThePictureResized() async throws {
        let (slot, url) = slot()
        defer { try? FileManager.default.removeItem(at: url) }
        slot.share(page(["hello"]))

        let answer = try await response(slot.current())

        #expect(answer.ok)
        #expect(answer.capture?.width == 300)
        let data = try #require(answer.capture?.imageBase64.flatMap { Data(base64Encoded: $0) })
        #expect(NSBitmapImageRep(data: data)?.pixelsWide == 300)
    }

    @Test func nothingSentSaysSo() async throws {
        let answer = try await response(nil)
        #expect(answer.error?.code == .nothingShared)
        #expect(answer.error?.hint?.contains("Send to AI") == true)
    }

    @Test func itStillNeedsPermission() async throws {
        let (slot, url) = slot()
        defer { try? FileManager.default.removeItem(at: url) }
        slot.share(page(["secret"]))

        let answer = try await response(slot.current(), consent: .denied)

        #expect(answer.error?.code == .consentDenied)
        #expect(answer.capture == nil)
    }
}

@Suite("Drag out")
struct DragOutTests {
    @Test func aSmallWobbleIsStillAClick() {
        #expect(!FileDrag.isDrag(from: .zero, to: CGPoint(x: 2, y: 2)))
        #expect(FileDrag.isDrag(from: .zero, to: CGPoint(x: 6, y: 0)))
    }

    @Test @MainActor func aDragHereDoesNotMoveTheWindow() {
        #expect(!DragSource.Source().mouseDownCanMoveWindow)
    }
}
