import CoreGraphics
import Foundation
import Testing

@testable import Ollo

@Suite("AgentService")
struct AgentServiceTests {
    private let backend = FakeBackend()
    private let consent = FakeConsent()

    private func service(captures: Recorder<String>? = nil) -> AgentService {
        makeService(backend: backend, consent: consent, captures: captures)
    }

    @Test("list-windows returns the windows from the backend")
    func listWindows() async throws {
        backend.windowList = [TestWindows.window(1, "Chrome", "GitHub")]

        let response = try await send(service(), #"{"command":"list-windows"}"#)

        #expect(response.ok)
        #expect(response.windows?.map(\.id) == [1])
    }

    @Test("list-displays returns the displays from the backend")
    func listDisplays() async throws {
        backend.displayList = [
            DisplayInfo(id: 1, isMain: true, isBuiltIn: true, width: 1710, height: 1112, scale: 2)
        ]

        let response = try await send(service(), #"{"command":"list-displays"}"#)

        #expect(response.ok)
        #expect(response.displays?.first?.scale == 2)
    }

    @Test("Invalid JSON is rejected before consent is requested")
    func invalidJSON() async throws {
        let response = try await send(service(), "this is not json")

        #expect(response.ok == false)
        #expect(response.error?.code == .invalidRequest)
        #expect(consent.asked.all.isEmpty)
    }

    @Test("A request that fails validation never reaches consent or the backend")
    func validationFirst() async throws {
        let response = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"region","x":0,"y":0,"width":0,"height":10}}"#
        )

        #expect(response.error?.code == .invalidRegion)
        #expect(consent.asked.all.isEmpty)
        #expect(backend.calls.all.isEmpty)
    }

    @Test("A denied request is refused and the backend is never touched")
    func denied() async throws {
        consent.outcome = .denied

        let response = try await send(service(), #"{"command":"list-windows"}"#)

        #expect(response.error?.code == .consentDenied)
        #expect(backend.calls.all.isEmpty)
    }

    @Test("An unanswered prompt reports consent_pending")
    func pending() async throws {
        consent.outcome = .pending

        let response = try await send(service(), #"{"command":"list-displays"}"#)

        #expect(response.error?.code == .consentPending)
        #expect(backend.calls.all.isEmpty)
    }

    @Test("The consent prompt describes what is being asked")
    func consentSummary() async throws {
        backend.windowList = [TestWindows.window(1, "Chrome", "GitHub")]

        _ = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"window","app":"Chrome","title":"GitHub"}}"#
        )

        let summary = try #require(consent.asked.all.first)
        #expect(summary.contains("Chrome") && summary.contains("GitHub"))
    }

    @Test("Capturing a window by app saves a file and reports it")
    func captureWindow() async throws {
        defer { backend.cleanUp() }
        backend.windowList = [
            TestWindows.window(1, "Chrome", "GitHub"),
            TestWindows.window(2, "Xcode", "Ollo", onScreen: false),
        ]
        let captures = Recorder<String>()

        let response = try await send(
            service(captures: captures),
            #"{"command":"capture","client_name":"claude-code","target":{"kind":"window","app":"xcode"}}"#
        )

        let result = try #require(response.capture)
        #expect(response.ok)
        #expect(backend.calls.all.contains("captureWindow 2"))
        #expect(FileManager.default.fileExists(atPath: result.path))
        #expect(result.width == 200 && result.height == 120)
        #expect(result.description.contains("Xcode"))
        #expect(result.imageBase64 == nil)
        #expect(captures.all.count == 1 && captures.all[0].contains("claude"))
    }

    @Test("Several matching windows report ambiguity with candidates")
    func ambiguous() async throws {
        backend.windowList = [
            TestWindows.window(7, "Chrome", "One"),
            TestWindows.window(9, "Chrome", "Two"),
        ]

        let response = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"window","app":"chrome"}}"#
        )

        let error = try #require(response.error)
        #expect(error.code == .ambiguousTarget)
        #expect(error.message.contains("7") && error.message.contains("9"))
        #expect(!backend.calls.all.contains { $0.hasPrefix("captureWindow") })
    }

    @Test("An unknown window is not_found")
    func notFound() async throws {
        backend.windowList = [TestWindows.window(1, "Chrome", "GitHub")]

        let response = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"window","app":"figma"}}"#
        )

        #expect(response.error?.code == .notFound)
    }

    @Test("A transparent capture is reported as blank_capture and nothing is saved")
    func blank() async throws {
        defer { backend.cleanUp() }
        backend.windowList = [TestWindows.window(1, "Chrome", "GitHub")]
        backend.image = TestImages.transparent()
        let captures = Recorder<String>()

        let response = try await send(
            service(captures: captures),
            #"{"command":"capture","target":{"kind":"window","window_id":1}}"#
        )

        #expect(response.error?.code == .blankCapture)
        #expect(backend.storedFiles.all.isEmpty)
        #expect(captures.all.isEmpty)
    }

    @Test("max_dimension downsizes the saved image")
    func maxDimension() async throws {
        defer { backend.cleanUp() }
        backend.image = TestImages.content(width: 1600, height: 800)

        let response = try await send(
            service(),
            #"{"command":"capture","max_dimension":400,"target":{"kind":"display"}}"#
        )

        let result = try #require(response.capture)
        #expect(result.width == 400 && result.height == 200)
        #expect(TestImages.pixelSize(of: URL(fileURLWithPath: result.path))?.width == 400)
    }

    @Test("inline returns the image as base64")
    func inline() async throws {
        defer { backend.cleanUp() }

        let response = try await send(
            service(),
            #"{"command":"capture","inline":true,"target":{"kind":"display","display_id":3}}"#
        )

        let result = try #require(response.capture)
        let base64 = try #require(result.imageBase64)
        let data = try #require(Data(base64Encoded: base64))

        #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47]))  // PNG signature
        #expect(backend.calls.all.contains("captureDisplay 3"))
    }

    @Test("A region capture passes the rectangle to the backend")
    func region() async throws {
        defer { backend.cleanUp() }

        let response = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"region","x":10,"y":20,"width":300,"height":150}}"#
        )

        #expect(response.ok)
        #expect(backend.calls.all.contains("captureRegion 300x150"))
    }

    @Test("Missing Screen Recording permission maps to screen_recording_denied")
    func permissionDenied() async throws {
        backend.failure = NSError(
            domain: AgentErrorMapper.screenCaptureKitDomain,
            code: AgentErrorMapper.userDeclinedCode
        )

        let response = try await send(service(), #"{"command":"capture","target":{"kind":"display"}}"#)

        #expect(response.error?.code == .screenRecordingDenied)
        #expect(response.error?.hint?.contains("Screen") == true)
    }

    @Test("An unexpected capture error becomes capture_failed with the underlying code")
    func captureFailed() async throws {
        backend.failure = NSError(
            domain: AgentErrorMapper.screenCaptureKitDomain,
            code: -3811,
            userInfo: [NSLocalizedDescriptionKey: "Failed to start stream"]
        )

        let response = try await send(service(), #"{"command":"capture","target":{"kind":"display"}}"#)

        #expect(response.error?.code == .captureFailed)
        #expect(response.error?.message.contains("-3811") == true)
    }

    @Test("Every failure carries a hint for the AI")
    func failuresHaveHints() async throws {
        consent.outcome = .denied
        let response = try await send(service(), #"{"command":"list-windows"}"#)

        #expect(response.error?.hint?.isEmpty == false)
    }

    @Test("A failed capture of an off-screen window explains what to do")
    func offScreenFailureExplained() async throws {
        backend.windowList = [TestWindows.window(5, "Claude", "Claude", onScreen: false)]
        backend.captureFailure = NSError(
            domain: AgentErrorMapper.screenCaptureKitDomain, code: -3811,
            userInfo: [NSLocalizedDescriptionKey: "Failed to start stream"]
        )

        let response = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"window","window_id":5}}"#
        )

        let error = try #require(response.error)
        #expect(error.code == .captureFailed)
        #expect(error.message.contains("current desktop"))
        #expect(error.message.contains("-3811"))
    }

    @Test("The same failure on a visible window is not blamed on the desktop")
    func onScreenFailureNotRewritten() async throws {
        backend.windowList = [TestWindows.window(5, "Claude", "Claude", onScreen: true)]
        backend.captureFailure = NSError(
            domain: AgentErrorMapper.screenCaptureKitDomain, code: -3811
        )

        let response = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"window","window_id":5}}"#
        )

        #expect(response.error?.code == .captureFailed)
        #expect(response.error?.message.contains("current desktop") == false)
    }

    @Test("The off-screen explanation applies only to off-screen windows")
    func explanationScope() {
        let error = NSError(domain: AgentErrorMapper.screenCaptureKitDomain, code: -3811)

        let offScreen = AgentService.explainOffScreenFailure(
            error, window: TestWindows.window(1, "A", "B", onScreen: false))
        let onScreen = AgentService.explainOffScreenFailure(
            error, window: TestWindows.window(1, "A", "B", onScreen: true))

        #expect(offScreen.code == .captureFailed)
        #expect(offScreen.message.contains("current desktop"))
        #expect(offScreen.message.contains("-3811"), "the original error code is kept")

        #expect(onScreen.code == .captureFailed)
        #expect(!onScreen.message.contains("current desktop"))
    }

    @Test("Other failures are not rewritten for off-screen windows")
    func otherFailuresUnchanged() {
        let denied = NSError(
            domain: AgentErrorMapper.screenCaptureKitDomain, code: AgentErrorMapper.userDeclinedCode)

        let result = AgentService.explainOffScreenFailure(
            denied, window: TestWindows.window(1, "A", "B", onScreen: false))

        #expect(result.code == .screenRecordingDenied)
    }
}
