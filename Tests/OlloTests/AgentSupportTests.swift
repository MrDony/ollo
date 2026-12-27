import AppKit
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

    @Test("A script run by an interpreter is identified by the script, not the interpreter")
    func scriptIdentity() {
        let python = ProcessDescriptor(
            pid: 5, path: "/opt/homebrew/bin/python3.12",
            arguments: ["python3", "/Users/me/tools/e2e.py", "--fast"],
            workingDirectory: "/Users/me"
        )

        let identity = ClientIdentity.resolve(
            ancestors: [process(9, "/usr/local/bin/ollo-cli"), python], reportedName: nil
        )

        #expect(identity.key == "/opt/homebrew/bin/python3.12 /Users/me/tools/e2e.py")
        #expect(identity.displayName == "e2e.py")
    }

    @Test("Two scripts run by the same interpreter get different keys")
    func differentScriptsDiffer() {
        func key(_ script: String) -> String {
            ClientIdentity.resolve(
                ancestors: [
                    ProcessDescriptor(
                        pid: 1, path: "/usr/bin/python3", arguments: ["python3", script],
                        workingDirectory: "/tmp")
                ],
                reportedName: nil
            ).key
        }

        #expect(key("/a/one.py") != key("/a/two.py"))
        #expect(key("/a/one.py") == key("/a/one.py"))
    }

    @Test("A relative script path is resolved against the working directory")
    func relativeScript() {
        let identity = ClientIdentity.resolve(
            ancestors: [
                ProcessDescriptor(
                    pid: 1, path: "/usr/bin/node", arguments: ["node", "./server/../index.js"],
                    workingDirectory: "/Users/me/app")
            ],
            reportedName: nil
        )

        #expect(identity.key == "/usr/bin/node /Users/me/app/index.js")
    }

    @Test("Interpreter options before the script are skipped")
    func optionsSkipped() {
        let identity = ClientIdentity.resolve(
            ancestors: [
                ProcessDescriptor(
                    pid: 1, path: "/usr/bin/python3", arguments: ["python3", "-u", "-B", "/x/run.py"])
            ],
            reportedName: nil
        )

        #expect(identity.key == "/usr/bin/python3 /x/run.py")
    }

    @Test("-m runs are identified by module, and -c one-liners by their code")
    func moduleAndInline() {
        func key(_ arguments: [String]) -> String {
            ClientIdentity.resolve(
                ancestors: [ProcessDescriptor(pid: 1, path: "/usr/bin/python3", arguments: arguments)],
                reportedName: nil
            ).key
        }

        #expect(key(["python3", "-m", "http.server"]) == "/usr/bin/python3 -m http.server")

        let one = key(["python3", "-c", "print(1)"])
        let two = key(["python3", "-c", "print(2)"])
        #expect(one != two)
        #expect(one == key(["python3", "-c", "print(1)"]), "the key is stable")
    }

    @Test("An interpreter with no readable script falls back to its own path")
    func interpreterWithoutScript() {
        let identity = ClientIdentity.resolve(
            ancestors: [ProcessDescriptor(pid: 1, path: "/usr/bin/python3", arguments: ["python3"])],
            reportedName: nil
        )

        #expect(identity.key == "/usr/bin/python3")
    }

    @Test("Programs that are not interpreters are unaffected by their arguments")
    func nonInterpreter() {
        let identity = ClientIdentity.resolve(
            ancestors: [
                ProcessDescriptor(pid: 1, path: "/Users/me/.local/bin/claude", arguments: ["claude", "--resume"])
            ],
            reportedName: nil
        )

        #expect(identity.key == "/Users/me/.local/bin/claude")
        #expect(identity.displayName == "claude")
    }

    @Test("Interpreter names are recognised")
    func interpreterNames() {
        for name in ["python3", "python3.12", "Python", "node", "ruby", "perl", "deno", "bun", "osascript"] {
            #expect(ClientIdentity.isInterpreter(name), "\(name)")
        }

        for name in ["claude", "Code", "ollo-cli", "zsh", "Xcode"] {
            #expect(!ClientIdentity.isInterpreter(name), "\(name)")
        }
    }

    @Test("A signed program is identified by its developer identity, not its path")
    func signedIdentity() {
        func identity(version: String) -> ClientIdentity {
            ClientIdentity.resolve(
                ancestors: [
                    ProcessDescriptor(
                        pid: 1,
                        path: "/Users/me/.vscode/extensions/claude-\(version)/claude",
                        signedKey: "team:Q6L2SF6YDW:com.anthropic.claude-code"
                    )
                ],
                reportedName: nil
            )
        }

        let old = identity(version: "2.1.314")
        let updated = identity(version: "2.1.358")

        #expect(old.key == "team:Q6L2SF6YDW:com.anthropic.claude-code")
        #expect(old.key == updated.key, "an update must not look like a new program")
        #expect(old.displayName == "claude")
    }

    @Test("A signed program keeps its path as a legacy key, so old approvals still apply")
    func legacyKey() {
        let identity = ClientIdentity.resolve(
            ancestors: [
                ProcessDescriptor(pid: 1, path: "/opt/x/claude", signedKey: "team:ABCDE12345:com.x.claude")
            ],
            reportedName: nil
        )

        #expect(identity.legacyKeys == ["/opt/x/claude"])
    }

    @Test("A program without a developer signature is identified by its path")
    func unsignedUsesPath() {
        let identity = ClientIdentity.resolve(
            ancestors: [ProcessDescriptor(pid: 1, path: "/opt/tools/agent")],
            reportedName: nil
        )

        #expect(identity.key == "/opt/tools/agent")
        #expect(identity.legacyKeys.isEmpty)
    }

    @Test("A signed interpreter is still identified by its script")
    func signedInterpreterUsesScript() {
        let identity = ClientIdentity.resolve(
            ancestors: [
                ProcessDescriptor(
                    pid: 1, path: "/usr/local/bin/node", arguments: ["node", "/work/server.js"],
                    signedKey: "team:HX7739G8FX:node")
            ],
            reportedName: nil
        )

        #expect(identity.key == "/usr/local/bin/node /work/server.js")
    }

    @Test("A program approved by its old path is still approved")
    @MainActor
    func legacyApprovalStillCounts() async {
        let suite = "ollo-tests-\(UUID().uuidString)"
        let store = ConsentStore(defaults: UserDefaults(suiteName: suite)!)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        store.allow("/opt/x/claude")

        let outcome = await ConsentCoordinator(store: store).authorize(
            client: ClientIdentity(
                displayName: "claude", key: "team:ABCDE12345:com.x.claude", reportedName: nil,
                legacyKeys: ["/opt/x/claude"]),
            summary: "anything"
        )

        #expect(outcome == .allowed)
    }

    @Test("Stored keys are shown with a readable name")
    func displayNames() {
        #expect(CodeIdentity.displayName(forKey: "team:Q6L2SF6YDW:com.anthropic.claude-code") == "com.anthropic.claude-code")
        #expect(CodeIdentity.displayName(forKey: "/usr/local/bin/claude") == "claude")
        #expect(CodeIdentity.displayName(forKey: "/usr/bin/python3 /work/run.py") == "run.py")
    }

    @Test("Apple's own programs and unsigned code have no developer identity")
    func noTeamForSystemOrAdhoc() {
        #expect(CodeIdentity.signedKey(pid: 1) == nil, "launchd")
        #expect(CodeIdentity.signedKey(pid: getpid()) == nil, "this test runner is ad-hoc signed")
        #expect(CodeIdentity.signedKey(pid: 999_999) == nil, "no such process")
    }

    @Test("A real developer-signed app on this Mac gets a team identity")
    func liveSignedApp() throws {
        // Any running app signed by a developer team will do; skip if there is none.
        let signed = NSWorkspace.shared.runningApplications.compactMap { app -> (String, String)? in
            guard let key = CodeIdentity.signedKey(pid: app.processIdentifier) else { return nil }
            return (app.bundleIdentifier ?? "?", key)
        }

        guard let (bundle, key) = signed.first else {
            print("Ollo tests: no developer-signed app is running, live signature check skipped")
            return
        }

        print("Ollo tests: \(bundle) -> \(key)")

        let parts = key.split(separator: ":")
        #expect(parts.count == 3 && parts[0] == "team")
        #expect(parts[1].count == 10, "a Team ID is 10 characters")
    }

    @Test("The command line of a running process can be read")
    func liveArguments() {
        let arguments = ProcessAncestry.arguments(of: getpid())

        #expect(!arguments.isEmpty)
        #expect((arguments[0] as NSString).lastPathComponent.isEmpty == false)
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
