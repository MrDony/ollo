import CoreGraphics
import Foundation
import Testing

@testable import Ollo

extension Integration {
    @Suite("Agent live backend")
    struct AgentLiveBackendTests {
        private let backend = LiveAgentBackend()

        @MainActor
        init() { Integration.prepare() }

        @Test("displays() includes the main display with a sensible scale")
        func displays() async throws {
            let displays = try await backend.displays()
            let main = try #require(displays.first { $0.isMain })

            #expect(main.id == CGMainDisplayID())
            #expect(main.width > 0 && main.height > 0)
            #expect(main.scale >= 1)
        }

        @Test("windows() lists windows with positive frames and titles that are strings")
        func windows() async throws {
            let windows = try await backend.windows()

            #expect(!windows.isEmpty)
            #expect(windows.allSatisfy { $0.frame.width > 0 && $0.frame.height > 0 })
            #expect(Set(windows.map(\.id)).count == windows.count, "window IDs are unique")
        }

        @Test("captureDisplay(nil) captures the main display at native size")
        func mainDisplay() async throws {
            let image = try await backend.captureDisplay(id: nil)
            let mode = try #require(CGDisplayCopyDisplayMode(CGMainDisplayID()))

            #expect(image.width == mode.pixelWidth)
            #expect(image.height == mode.pixelHeight)
            #expect(BlankImageDetector.classify(image) != .transparent)
        }

        @Test("captureRegion returns the requested size at native density")
        func region() async throws {
            let displays = try await backend.displays()
            let main = try #require(displays.first { $0.isMain })

            let image = try await backend.captureRegion(
                displayID: nil,
                rect: CGRect(x: 0, y: 0, width: 200, height: 100)
            )

            #expect(image.width == Int(200 * main.scale))
            #expect(image.height == Int(100 * main.scale))
        }

        @Test("A region outside the display is rejected")
        func regionOutside() async throws {
            let displays = try await backend.displays()
            let main = try #require(displays.first { $0.isMain })

            await #expect(throws: ScreenshotService.CaptureError.self) {
                try await backend.captureRegion(
                    displayID: nil,
                    rect: CGRect(x: Double(main.width) - 50, y: 0, width: 200, height: 100)
                )
            }
        }

        @Test("An unknown window or display is not_found")
        func unknownTargets() async throws {
            do {
                _ = try await backend.captureWindow(id: 4_000_000_000)
                Issue.record("expected an error")
            } catch {
                #expect(AgentErrorMapper.map(error).code == .notFound)
            }

            do {
                _ = try await backend.captureDisplay(id: 4_000_000_000)
                Issue.record("expected an error")
            } catch {
                #expect(AgentErrorMapper.map(error).code == .notFound)
            }
        }

        @Test("The full pipeline with the live backend saves a native-size file")
        func pipeline() async throws {
            let consent = FakeConsent()
            let service = AgentService(
                backend: backend,
                consent: consent,
                identify: { _, _ in
                    ClientIdentity(displayName: "test", key: "/test", reportedName: nil)
                },
                didCapture: { _, _, _ in }
            )

            let response = try await send(
                service, #"{"command":"capture","target":{"kind":"display"}}"#
            )

            let result = try #require(response.capture)
            let url = URL(fileURLWithPath: result.path)
            defer { try? FileManager.default.removeItem(at: url) }

            let mode = try #require(CGDisplayCopyDisplayMode(CGMainDisplayID()))

            #expect(response.ok)
            #expect(result.width == mode.pixelWidth)
            #expect(TestImages.pixelSize(of: url)?.width == mode.pixelWidth)
        }
    }
}
