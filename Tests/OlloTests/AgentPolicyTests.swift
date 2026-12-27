import CoreGraphics
import Foundation
import Testing

@testable import Ollo

@Suite("AppDenylist")
struct AppDenylistTests {
    private let builtIn = AppDenylist(entries: AppConfig.shared.agent.blockedApps)

    @Test("Password managers are blocked by bundle ID")
    func bundleIDs() {
        for bundle in [
            "com.1password.1password", "com.agilebits.onepassword7", "com.apple.keychainaccess",
            "com.apple.Passwords", "com.bitwarden.desktop", "org.keepassxc.keepassxc",
            "com.lastpass.LastPass", "com.dashlane.dashlane", "com.enpass.Enpass",
        ] {
            #expect(builtIn.isBlocked(appName: "Whatever", bundleID: bundle), "\(bundle)")
        }
    }

    @Test("Password managers are blocked by name when the bundle ID is unknown")
    func names() {
        for name in ["Keychain Access", "1Password 7 - Password Manager", "Bitwarden", "KeePassXC"] {
            #expect(builtIn.isBlocked(appName: name, bundleID: nil), "\(name)")
        }
    }

    @Test("Ordinary apps are not blocked")
    func ordinaryApps() {
        let apps: [(String, String)] = [
            ("Google Chrome", "com.google.Chrome"), ("Xcode", "com.apple.dt.Xcode"),
            ("Terminal", "com.apple.Terminal"), ("Code", "com.microsoft.VSCode"),
            ("Finder", "com.apple.finder"), ("Password Reset Tester", "com.acme.resettester"),
        ]

        for (name, bundle) in apps {
            #expect(!builtIn.isBlocked(appName: name, bundleID: bundle), "\(name)")
        }
    }

    @Test("Matching ignores case")
    func caseInsensitive() {
        let list = AppDenylist(entries: ["FIGMA", "Com.Acme.Secret"])

        #expect(list.isBlocked(appName: "figma", bundleID: nil))
        #expect(list.isBlocked(appName: "x", bundleID: "com.acme.secret.helper"))
    }

    @Test("A bundle ID entry does not match an app name, and a name entry not a bundle ID")
    func kindsDoNotMix() {
        #expect(!AppDenylist(entries: ["com.acme"]).isBlocked(appName: "com.acme", bundleID: nil))
        #expect(!AppDenylist(entries: ["acme"]).isBlocked(appName: "Other", bundleID: "com.acme.x"))
    }

    @Test("Entries are trimmed, lowercased, de-duplicated and blanks dropped")
    func normalized() {
        let list = AppDenylist(entries: ["  Figma ", "figma", "", "   ", "Sketch"])
        #expect(list.entries == ["figma", "sketch"])
    }

    @Test("An empty list blocks nothing")
    func none() {
        #expect(!AppDenylist.none.isBlocked(appName: "1Password", bundleID: "com.1password.1password"))
    }

    @Test("Apps added in Settings are saved and combined with the built-in list")
    func userAdditions() {
        let suite = "ollo-tests-\(UUID().uuidString)"
        let store = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        defer { UserDefaults().removePersistentDomain(forName: suite) }

        #expect(store.extraBlockedApps.isEmpty)

        store.extraBlockedApps = ["Figma", "com.acme.secret"]

        #expect(store.extraBlockedApps == ["Figma", "com.acme.secret"])

        let combined = AppDenylist(entries: AppConfig.shared.agent.blockedApps + store.extraBlockedApps)
        #expect(combined.isBlocked(appName: "Figma", bundleID: nil))
        #expect(combined.isBlocked(appName: "1Password", bundleID: nil))
    }
}

@Suite("AuditLog")
struct AuditLogTests {
    private func makeURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("ollo-audit-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("ai-activity.jsonl")
    }

    private func entry(_ n: Int = 0, outcome: String = "ok") -> AuditEntry {
        AuditEntry(
            time: Date(timeIntervalSince1970: 1_800_000_000 + Double(n)),
            client: "claude", program: "/usr/local/bin/claude", command: "capture",
            detail: "Chrome: GitHub \(n)", outcome: outcome, path: "/tmp/a\(n).png"
        )
    }

    private func lines(_ url: URL) throws -> [[String: Any]] {
        try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n")
            .map { try #require(try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }
    }

    @Test("Each entry is one JSON line with the expected fields")
    func writesLines() throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let log = FileAuditLog(url: url)

        log.record(entry(1))
        log.record(entry(2, outcome: "consent_denied"))

        let written = try lines(url)
        #expect(written.count == 2)
        #expect(written[0]["client"] as? String == "claude")
        #expect(written[0]["program"] as? String == "/usr/local/bin/claude")
        #expect(written[0]["command"] as? String == "capture")
        #expect(written[0]["outcome"] as? String == "ok")
        #expect(written[0]["path"] as? String == "/tmp/a1.png")
        #expect(written[1]["outcome"] as? String == "consent_denied")
        #expect((written[0]["time"] as? String)?.hasSuffix("Z") == true, "ISO 8601 time")
    }

    @Test("The file is private to the user")
    func permissions() throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        FileAuditLog(url: url).record(entry())

        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect((attributes[.posixPermissions] as? Int) == 0o600)
    }

    @Test("Entries are appended, not overwritten, across instances")
    func appends() throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        FileAuditLog(url: url).record(entry(1))
        FileAuditLog(url: url).record(entry(2))

        #expect(try lines(url).count == 2)
    }

    @Test("A large file is moved aside so the log cannot grow without limit")
    func rotates() throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let log = FileAuditLog(url: url, maxBytes: 600)

        for n in 0..<20 { log.record(entry(n)) }

        let archive = url.appendingPathExtension("1")
        #expect(FileManager.default.fileExists(atPath: archive.path))

        let size = try #require(
            try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
        #expect(size < 1500)
        #expect(try lines(url).allSatisfy { $0["client"] as? String == "claude" })
    }

    @Test("Simultaneous writers never corrupt a line")
    func concurrent() throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let log = FileAuditLog(url: url)

        DispatchQueue.concurrentPerform(iterations: 100) { n in
            log.record(entry(n))
        }

        let written = try lines(url)
        #expect(written.count == 100)
        #expect(Set(written.compactMap { $0["detail"] as? String }).count == 100)
    }
}

@Suite("AgentService policy")
struct AgentPolicyTests {
    private let backend = FakeBackend()
    private let consent = FakeConsent()
    private let audit = MemoryAuditLog()
    private let denylist = MutableDenylist(AppDenylist(entries: ["com.1password", "keychain access"]))

    private func service() -> AgentService {
        makeService(backend: backend, consent: consent, denylist: denylist, audit: audit)
    }

    private func seedWindows() {
        backend.windowList = [
            WindowInfo(
                id: 1, app: "Google Chrome", bundleId: "com.google.Chrome", title: "GitHub",
                isOnScreen: true, frame: AgentFrame(x: 0, y: 0, width: 800, height: 600)),
            WindowInfo(
                id: 2, app: "1Password", bundleId: "com.1password.1password", title: "Vault",
                isOnScreen: true, frame: AgentFrame(x: 0, y: 0, width: 800, height: 600)),
            WindowInfo(
                id: 3, app: "Keychain Access", bundleId: nil, title: "Keychain Access",
                isOnScreen: false, frame: AgentFrame(x: 0, y: 0, width: 800, height: 600)),
        ]
    }

    @Test("Blocked apps are not listed at all")
    func hiddenFromList() async throws {
        seedWindows()

        let response = try await send(service(), #"{"command":"list-windows"}"#)

        #expect(response.windows?.map(\.id) == [1])
    }

    @Test("Capturing a blocked app by name says it is blocked, and captures nothing")
    func blockedByName() async throws {
        seedWindows()

        let response = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"window","app":"1password"}}"#
        )

        #expect(response.error?.code == .targetBlocked)
        #expect(response.error?.hint?.contains("Settings") == true)
        #expect(!backend.calls.all.contains { $0.hasPrefix("captureWindow") })
    }

    @Test("Capturing a blocked window by ID is refused the same way")
    func blockedByID() async throws {
        seedWindows()

        for id in [2, 3] {
            let response = try await send(
                service(),
                #"{"command":"capture","target":{"kind":"window","window_id":\#(id)}}"#
            )

            #expect(response.error?.code == .targetBlocked, "window \(id)")
        }

        #expect(!backend.calls.all.contains { $0.hasPrefix("captureWindow") })
    }

    @Test("A title that only a blocked window has is blocked, not 'not found'")
    func blockedByTitle() async throws {
        seedWindows()

        let response = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"window","title":"vault"}}"#
        )

        #expect(response.error?.code == .targetBlocked)
    }

    @Test("A window that does not exist is still not_found")
    func stillNotFound() async throws {
        seedWindows()

        let response = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"window","app":"figma"}}"#
        )

        #expect(response.error?.code == .notFound)
    }

    @Test("Allowed windows are unaffected")
    func allowedStillWork() async throws {
        defer { backend.cleanUp() }
        seedWindows()

        let response = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"window","app":"chrome"}}"#
        )

        #expect(response.ok)
        #expect(backend.calls.all.contains("captureWindow 1"))
    }

    @Test("Display and region captures tell the backend to leave blocked apps out")
    func displayAndRegionExclude() async throws {
        defer { backend.cleanUp() }

        _ = try await send(service(), #"{"command":"capture","target":{"kind":"display"}}"#)
        _ = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"region","x":0,"y":0,"width":100,"height":50}}"#
        )

        #expect(backend.exclusions.all.count == 2)
        #expect(backend.exclusions.all.allSatisfy { $0 == denylist.value })
        #expect(backend.exclusions.all.allSatisfy { !$0.entries.isEmpty })
    }

    @Test("Changes to the blocked list apply to the next request")
    func appliesImmediately() async throws {
        seedWindows()
        let service = service()

        denylist.value = .none
        let open = try await send(service, #"{"command":"list-windows"}"#)
        #expect(open.windows?.count == 3)

        denylist.value = AppDenylist(entries: ["chrome"])
        let restricted = try await send(service, #"{"command":"list-windows"}"#)
        #expect(Set(restricted.windows?.map(\.id) ?? []) == [2, 3])
    }

    // MARK: - Audit

    @Test("A successful capture is recorded with the client, target and saved path")
    func auditSuccess() async throws {
        defer { backend.cleanUp() }
        seedWindows()

        let response = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"window","window_id":1}}"#
        )

        let entry = try #require(audit.entries.all.first)
        #expect(audit.entries.all.count == 1)
        #expect(entry.client == "claude")
        #expect(entry.program == "/usr/local/bin/claude")
        #expect(entry.command == "capture")
        #expect(entry.outcome == "ok")
        #expect(entry.detail.contains("Google Chrome"))
        #expect(entry.path == response.capture?.path)
    }

    @Test("A refused request is recorded with the reason")
    func auditRefusals() async throws {
        seedWindows()

        _ = try await send(
            service(),
            #"{"command":"capture","target":{"kind":"window","app":"1password"}}"#
        )

        consent.outcome = .denied
        _ = try await send(service(), #"{"command":"list-windows"}"#)

        consent.outcome = .pending
        _ = try await send(service(), #"{"command":"list-displays"}"#)

        #expect(audit.entries.all.map(\.outcome) == ["target_blocked", "consent_denied", "consent_pending"])
        #expect(audit.entries.all.allSatisfy { $0.path == nil })
    }

    @Test("Listing is recorded too")
    func auditList() async throws {
        seedWindows()

        _ = try await send(service(), #"{"command":"list-windows"}"#)

        let entry = try #require(audit.entries.all.first)
        #expect(entry.command == "list-windows")
        #expect(entry.outcome == "ok")
    }

    @Test("Requests that are not valid are not recorded as client activity")
    func auditIgnoresInvalid() async throws {
        _ = try await send(service(), "not json")
        _ = try await send(service(), #"{"command":"capture"}"#)

        #expect(audit.entries.all.isEmpty)
    }

    @Test("A failed capture is recorded with its error code")
    func auditFailure() async throws {
        backend.failure = NSError(
            domain: AgentErrorMapper.screenCaptureKitDomain,
            code: AgentErrorMapper.userDeclinedCode
        )

        _ = try await send(service(), #"{"command":"capture","target":{"kind":"display"}}"#)

        #expect(audit.entries.all.first?.outcome == "screen_recording_denied")
    }
}
