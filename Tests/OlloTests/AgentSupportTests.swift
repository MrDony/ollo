import CoreGraphics
import Foundation
import Testing

@testable import Ollo

@Suite("ClientIdentity")
struct ClientIdentityTests {
    private func process(_ pid: Int32, _ path: String) -> ProcessDescriptor {
        ProcessDescriptor(pid: pid, path: path)
    }

    @Test("Skips the ollo tool and shells to find the real program")
    func skipsWrappers() {
        let identity = ClientIdentity.resolve(
            ancestors: [
                process(10, "/usr/local/bin/ollo-cli"),
                process(9, "/bin/zsh"),
                process(8, "/Users/me/.local/bin/claude"),
                process(7, "/Applications/Code.app/Contents/MacOS/Code"),
            ],
            reportedName: "claude-code"
        )

        #expect(identity.displayName == "claude")
        #expect(identity.key == "/Users/me/.local/bin/claude")
        #expect(identity.reportedName == "claude-code")
    }

    @Test("A program that launches the tool directly is the client")
    func directParent() {
        let identity = ClientIdentity.resolve(
            ancestors: [process(2, "/usr/local/bin/ollo-cli"), process(1, "/opt/tools/agent")],
            reportedName: nil
        )

        #expect(identity.key == "/opt/tools/agent")
    }

    @Test("If every ancestor is a wrapper, the outermost one is used")
    func allWrappers() {
        let identity = ClientIdentity.resolve(
            ancestors: [process(3, "/usr/local/bin/ollo-cli"), process(2, "/bin/zsh")],
            reportedName: nil
        )

        #expect(identity.key == "/bin/zsh")
    }

    @Test("No ancestors gives an unknown client")
    func none() {
        let identity = ClientIdentity.resolve(ancestors: [], reportedName: "x")

        #expect(identity.key == "unknown")
        #expect(identity.displayName == "x")
    }

    @Test("The reported name never changes the key")
    func reportedNameIsNotTrusted() {
        let ancestors = [process(2, "/usr/local/bin/ollo-cli"), process(1, "/opt/evil/tool")]

        let a = ClientIdentity.resolve(ancestors: ancestors, reportedName: "claude")
        let b = ClientIdentity.resolve(ancestors: ancestors, reportedName: nil)

        #expect(a.key == b.key)
    }

    @Test("The live process ancestry of this test starts with this process")
    func liveAncestry() {
        let ancestors = ProcessAncestry.ancestors(of: getpid())

        #expect(ancestors.first?.pid == getpid())
        #expect(ancestors.count >= 2)
        #expect(ancestors.allSatisfy { !$0.path.isEmpty })
    }
}

@Suite("ConsentStore and coordinator")
struct ConsentTests {
    private func makeStore() -> (ConsentStore, String) {
        let suite = "ollo-tests-\(UUID().uuidString)"
        return (ConsentStore(defaults: UserDefaults(suiteName: suite)!), suite)
    }

    @Test("Allow and revoke")
    func allowAndRevoke() {
        let (store, suite) = makeStore()
        defer { UserDefaults().removePersistentDomain(forName: suite) }

        #expect(store.allowed.isEmpty)

        store.allow("/bin/a")
        store.allow("/bin/b")
        store.allow("/bin/a")  // no duplicate

        #expect(store.allowed == ["/bin/a", "/bin/b"])
        #expect(store.isAllowed("/bin/a"))

        store.revoke("/bin/a")

        #expect(store.allowed == ["/bin/b"])
        #expect(!store.isAllowed("/bin/a"))
    }

    @Test("A previously approved program is allowed without a prompt")
    @MainActor
    func approvedSkipsPrompt() async {
        let (store, suite) = makeStore()
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        store.allow("/usr/local/bin/claude")

        let coordinator = ConsentCoordinator(store: store)
        let outcome = await coordinator.authorize(
            client: ClientIdentity(
                displayName: "claude", key: "/usr/local/bin/claude", reportedName: nil
            ),
            summary: "anything"
        )

        #expect(outcome == .allowed)
    }

    @Test("A revoked program is no longer allowed")
    func revokedIsNotAllowed() {
        let (store, suite) = makeStore()
        defer { UserDefaults().removePersistentDomain(forName: suite) }

        store.allow("/bin/x")
        store.revoke("/bin/x")

        #expect(!store.isAllowed("/bin/x"))
    }
}

@Suite("Race")
struct RaceTests {
    @Test("A task that finishes in time returns its value")
    func finishes() async {
        let task = Task<Int, Never> { 42 }
        #expect(await Race.firstResult(of: task, timeout: 5) == 42)
    }

    @Test("A slow task times out, and keeps running")
    func timesOut() async {
        let task = Task<Int, Never> {
            try? await Task.sleep(nanoseconds: 800_000_000)
            return 1
        }

        #expect(await Race.firstResult(of: task, timeout: 0.1) == nil)
        #expect(await task.value == 1)
    }
}

@Suite("ImageResizer")
struct ImageResizerTests {
    @Test("Large images are scaled to fit, keeping the aspect ratio")
    func downscales() {
        let result = ImageResizer.downscale(TestImages.content(width: 2000, height: 1000), maxDimension: 500)
        #expect(result.width == 500 && result.height == 250)
    }

    @Test("Tall images are limited on the longest side")
    func tall() {
        let result = ImageResizer.downscale(TestImages.content(width: 300, height: 1200), maxDimension: 600)
        #expect(result.width == 150 && result.height == 600)
    }

    @Test("Images already small enough are returned unchanged")
    func unchanged() {
        let image = TestImages.content(width: 400, height: 300)
        let result = ImageResizer.downscale(image, maxDimension: 800)
        #expect(result.width == 400 && result.height == 300)
    }

    @Test("A resized image keeps its content")
    func keepsContent() {
        let result = ImageResizer.downscale(TestImages.content(width: 2000, height: 1000), maxDimension: 500)
        #expect(BlankImageDetector.classify(result) == .normal)
    }
}

@Suite("AgentErrorMapper")
struct AgentErrorMapperTests {
    @Test("An AgentError passes through unchanged")
    func passThrough() {
        let error = AgentError(.notFound, "x")
        #expect(AgentErrorMapper.map(error) == error)
    }

    @Test("Capture errors map to the matching codes")
    func captureErrors() {
        #expect(AgentErrorMapper.map(ScreenshotService.CaptureError.noDisplay).code == .notFound)
        #expect(AgentErrorMapper.map(ScreenshotService.CaptureError.invalidRegion).code == .invalidRegion)
        #expect(AgentErrorMapper.map(ScreenshotService.CaptureError.saveFailed).code == .captureFailed)
    }

    @Test("userDeclined maps to screen_recording_denied")
    func userDeclined() {
        let error = NSError(domain: AgentErrorMapper.screenCaptureKitDomain, code: -3801)
        #expect(AgentErrorMapper.map(error).code == .screenRecordingDenied)
    }

    @Test("Other ScreenCaptureKit errors keep their code in the message")
    func otherErrors() {
        let error = NSError(domain: AgentErrorMapper.screenCaptureKitDomain, code: -3811)
        let mapped = AgentErrorMapper.map(error)

        #expect(mapped.code == .captureFailed)
        #expect(mapped.message.contains("-3811"))
    }
}
