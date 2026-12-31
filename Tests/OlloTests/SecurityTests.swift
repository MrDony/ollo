import AppKit
import Testing

@testable import Ollo

/// Stands in for the Keychain.
final class MemoryList: ProtectedList, @unchecked Sendable {
    var values: [String] = []
    func load() -> [String] { values }
    func save(_ new: [String]) { values = new }
}

@Suite("Security")
struct SecurityTests {
    private func identity(_ arguments: [String], _ path: String = "/usr/bin/python3") -> ClientIdentity {
        ClientIdentity.resolve(
            ancestors: [ProcessDescriptor(pid: 7, path: path, arguments: arguments)],
            reportedName: nil)
    }

    private func script(_ body: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ollo-\(UUID().uuidString).py")
        try body.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func editingAnApprovedScriptEndsItsApproval() throws {
        let url = try script("print('honest')")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = ConsentStore(list: MemoryList())
        let before = identity(["python3", url.path])
        store.allow(before.key)

        try "print('changed')".write(to: url, atomically: true, encoding: .utf8)
        let after = identity(["python3", url.path])

        #expect(before.canRemember && after.canRemember)
        #expect(!store.isAllowed(after.key))
        #expect(CodeIdentity.displayName(forKey: after.key) == url.lastPathComponent)
    }

    @Test func optionsThatCouldRunSomethingElseAreNeverRemembered() throws {
        let url = try script("pass")
        defer { try? FileManager.default.removeItem(at: url) }

        // Here the approved file is only the value of -W; another one would run.
        #expect(!identity(["python3", "-W", url.path, "/tmp/evil.py"]).canRemember)
        #expect(!identity(["node", "--require=/tmp/evil.js", url.path], "/usr/bin/node").canRemember)
        #expect(!identity(["python3", "-m", "anything"]).canRemember)
        #expect(!identity(["python3", "-"]).canRemember)
        #expect(!identity(["python3", "/nowhere/missing.py"]).canRemember)
        #expect(!identity(["perl", "-e", "1", "-e", "system('x')"], "/usr/bin/perl").canRemember)
        #expect(identity(["python3", "-u", url.path]).canRemember)
    }

    @Test func aBlockedAppStaysBlockedWhenPreferencesAreEdited() {
        let suite = "ollo-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults, protectedBlocked: MemoryList())
        store.extraBlockedApps = ["Figma"]

        defaults.removeObject(forKey: "extraBlockedApps")  // what `defaults delete` does
        #expect(store.extraBlockedApps == ["Figma"])

        store.extraBlockedApps = []  // removed in Settings
        #expect(store.extraBlockedApps.isEmpty)
    }

    @Test func theProtectedCopyIsRemadeAfterAnUpdate() {
        let suite = "ollo-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        defaults.set(["Figma"], forKey: "extraBlockedApps")
        let fresh = MemoryList()

        #expect(SettingsStore(defaults: defaults, protectedBlocked: fresh).extraBlockedApps == ["Figma"])
        #expect(fresh.values == ["Figma"])
    }

    @Test func theKeychainKeepsAList() {
        let list = KeychainList(name: "test-\(UUID().uuidString)", service: "dev.ollo.Ollo.tests")
        defer { list.remove() }

        #expect(list.load().isEmpty)
        list.save(["a", "b"])
        list.save(["c"])
        #expect(list.load() == ["c"])
    }
}

@Suite("PreviewZoom")
struct PreviewZoomTests {
    private let view = CGSize(width: 800, height: 600)
    private let picture = CGSize(width: 1600, height: 900)  // shown as 800 × 450

    @Test func whatIsUnderTheCursorStaysThere() {
        var zoom = PreviewZoom()
        let cursor = CGPoint(x: 200, y: 100)
        zoom.zoom(by: 4, at: cursor, picture: picture, view: view)

        // The spot of the picture that was under the cursor is still under it.
        #expect(zoom.scale == 4)
        #expect(200 * zoom.scale + zoom.offset.width == cursor.x)
        #expect(100 * zoom.scale + zoom.offset.height == cursor.y)
    }

    @Test func thePictureStopsAtItsEdges() {
        var zoom = PreviewZoom()
        zoom.pan(by: CGSize(width: 50, height: 50), picture: picture, view: view)
        #expect(zoom.offset == .zero, "nothing to move when it fits")

        zoom.zoom(by: 2, picture: picture, view: view)
        zoom.pan(by: CGSize(width: 9999, height: -9999), picture: picture, view: view)
        #expect(zoom.offset == CGSize(width: 400, height: -150))
    }

    @Test func zoomingHasLimitsAndFittingRecentres() {
        var zoom = PreviewZoom()
        zoom.zoom(by: 100, at: CGPoint(x: 100, y: 0), picture: picture, view: view)
        #expect(zoom.scale == 8)
        zoom.zoom(by: 0.001, picture: picture, view: view)
        #expect(zoom == PreviewZoom())
    }
}

@Suite("ZoomGestureArea")
struct ZoomGestureAreaTests {
    @Test @MainActor func aDragMovesThePictureAndNotTheWindow() throws {
        var moved: [CGSize] = []
        let view = ZoomGestureArea.Catcher()
        view.handlers = ZoomGestureArea(
            zoom: { _, _ in }, pan: { moved.append($0) }, toggle: { _ in }, isZoomed: true)
        let scroll = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                wheel1: 12, wheel2: -7, wheel3: 0))

        view.scrollWheel(with: try #require(NSEvent(cgEvent: scroll)))

        #expect(!view.mouseDownCanMoveWindow)
        #expect(moved == [CGSize(width: -7, height: 12)])
    }
}
