import Testing

@testable import Ollo

@Suite("WindowMatcher")
struct WindowMatcherTests {
    private func window(
        _ id: UInt32, _ app: String, _ title: String,
        bundle: String? = nil, onScreen: Bool = true
    ) -> WindowInfo {
        WindowInfo(
            id: id, app: app, bundleId: bundle, title: title, isOnScreen: onScreen,
            frame: AgentFrame(x: 0, y: 0, width: 800, height: 600)
        )
    }

    private var windows: [WindowInfo] {
        [
            window(1, "Google Chrome", "GitHub", bundle: "com.google.Chrome"),
            window(2, "Google Chrome", "GitHub Actions", bundle: "com.google.Chrome", onScreen: false),
            window(3, "Google Chrome", "Claude", bundle: "com.google.Chrome"),
            window(4, "Xcode", "Ollo — ContentView.swift", bundle: "com.apple.dt.Xcode", onScreen: false),
            window(5, "Terminal", "zsh", bundle: "com.apple.Terminal"),
        ]
    }

    @Test("Window ID is exact and ignores other fields")
    func byID() {
        #expect(WindowMatcher.match(WindowQuery(windowId: 4, app: "nonsense"), in: windows)
            == .found(windows[3]))
        #expect(WindowMatcher.match(WindowQuery(windowId: 99), in: windows) == .notFound)
    }

    @Test("App name matches by substring, ignoring case")
    func byApp() {
        #expect(WindowMatcher.match(WindowQuery(app: "xcode"), in: windows) == .found(windows[3]))
        #expect(WindowMatcher.match(WindowQuery(app: "TERM"), in: windows) == .found(windows[4]))
    }

    @Test("App can be given as a bundle identifier")
    func byBundle() {
        #expect(WindowMatcher.match(WindowQuery(app: "com.apple.Terminal"), in: windows)
            == .found(windows[4]))
    }

    @Test("Several matches are ambiguous and sorted by ID")
    func ambiguous() {
        let result = WindowMatcher.match(WindowQuery(app: "chrome"), in: windows.reversed())

        #expect(result == .ambiguous([windows[0], windows[1], windows[2]]))
    }

    @Test("An exact title wins over longer substring matches")
    func exactTitleWins() {
        // "GitHub" is a substring of "GitHub Actions" but exactly equals window 1.
        #expect(WindowMatcher.match(WindowQuery(app: "chrome", title: "github"), in: windows)
            == .found(windows[0]))
    }

    @Test("App and title must both match")
    func appAndTitle() {
        #expect(WindowMatcher.match(WindowQuery(app: "xcode", title: "github"), in: windows)
            == .notFound)
        #expect(WindowMatcher.match(WindowQuery(app: "chrome", title: "claude"), in: windows)
            == .found(windows[2]))
    }

    @Test("Title alone searches every app")
    func titleOnly() {
        #expect(WindowMatcher.match(WindowQuery(title: "zsh"), in: windows) == .found(windows[4]))
    }

    @Test("Off-screen windows can be found")
    func offScreenFound() {
        #expect(WindowMatcher.match(WindowQuery(title: "ContentView"), in: windows)
            == .found(windows[3]))
    }

    @Test("No match, and an empty list, are not found")
    func notFound() {
        #expect(WindowMatcher.match(WindowQuery(app: "figma"), in: windows) == .notFound)
        #expect(WindowMatcher.match(WindowQuery(app: "chrome"), in: []) == .notFound)
    }

    @Test("Blank query text is ignored, not matched against everything")
    func blankQueryText() {
        // With only blank fields nothing narrows the list; callers reject this first
        // via AgentRequest.validate(), so it must not silently pick a window.
        let result = WindowMatcher.match(WindowQuery(app: "  ", title: ""), in: windows)
        #expect(result != .found(windows[0]))
    }
}
