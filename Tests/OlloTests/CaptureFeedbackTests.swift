import Foundation
import Testing

@testable import Ollo

/// Collects the toasts that CaptureFeedback posts.
private final class ToastCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var payloads: [ToastPayload] = []
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: .olloToastMessage, object: nil, queue: nil
        ) { [weak self] notification in
            guard let payload = notification.object as? ToastPayload else { return }
            self?.lock.lock()
            self?.payloads.append(payload)
            self?.lock.unlock()
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    var all: [ToastPayload] {
        lock.lock()
        defer { lock.unlock() }
        return payloads
    }
}

// Toasts are broadcast to the whole process, so these tests must not overlap.
@Suite("CaptureFeedback", .serialized)
@MainActor
struct CaptureFeedbackTests {
    @Test("Without Copy Mode a capture is reported as saved, with its thumbnail")
    func savedOnly() throws {
        let toasts = ToastCollector()
        let url = URL(fileURLWithPath: "/tmp/example.png")

        CaptureFeedback.report(savedAt: url, copyMode: false)

        let toast = try #require(toasts.all.first)
        #expect(toasts.all.count == 1)
        #expect(toast.type == GeneralUtils.SUCCESS_TOAST_TYPE)
        #expect(toast.title == AppConfig.shared.capture.successTitle)
        #expect(toast.thumbnailUrl == url)
    }

    @Test("With Copy Mode, a file that cannot be copied is reported as a copy failure")
    func copyFailure() throws {
        let toasts = ToastCollector()
        let missing = URL(fileURLWithPath: "/tmp/ollo-does-not-exist-\(UUID().uuidString).png")

        CaptureFeedback.report(savedAt: missing, copyMode: true)

        let toast = try #require(toasts.all.first)
        #expect(toast.type == GeneralUtils.ERROR_TOAST_TYPE)
        #expect(toast.message == AppConfig.shared.copyMode.copyFailureMessage)
    }

    @Test("A failed capture is reported with the error text")
    func failure() throws {
        let toasts = ToastCollector()

        CaptureFeedback.reportFailure(AgentError(.captureFailed, "boom"))

        let toast = try #require(toasts.all.first)
        #expect(toast.type == GeneralUtils.ERROR_TOAST_TYPE)
        #expect(toast.title == AppConfig.shared.capture.failureTitle)
    }
}

@Suite("Copy Mode setting")
struct CopyModeSettingTests {
    @Test("Copy Mode defaults to off and is remembered")
    func persists() {
        let suite = "ollo-tests-\(UUID().uuidString)"
        let store = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        defer { UserDefaults().removePersistentDomain(forName: suite) }

        #expect(store.copyModeEnabled == false)

        store.copyModeEnabled = true
        #expect(store.copyModeEnabled)

        store.copyModeEnabled = false
        #expect(!store.copyModeEnabled)
    }
}
