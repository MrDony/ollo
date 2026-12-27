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
            let image = try await backend.captureDisplay(id: nil, excluding: .none)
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
                rect: CGRect(x: 0, y: 0, width: 200, height: 100),
                excluding: .none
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
                    rect: CGRect(x: Double(main.width) - 50, y: 0, width: 200, height: 100),
                    excluding: .none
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
                _ = try await backend.captureDisplay(id: 4_000_000_000, excluding: .none)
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

        @Test("A blocked app really disappears from a full-display capture")
        func blockedAppIsCutOut() async throws {
            let windows = try await backend.windows()
            let displays = try await backend.displays()
            let main = try #require(displays.first { $0.isMain })
            let screenArea = Double(main.width * main.height)

            // An app whose on-screen windows cover most of the display, so removing it
            // must change the picture a lot.
            let covering = windows.filter { window in
                window.isOnScreen && window.frame.width * window.frame.height > screenArea * 0.5
            }

            guard let target = covering.first else {
                print("Ollo tests: no large on-screen window, blocked-app capture check skipped")
                return
            }

            let plain = try await backend.captureDisplay(id: nil, excluding: .none)
            let hidden = try await backend.captureDisplay(
                id: nil,
                excluding: AppDenylist(entries: [target.app])
            )

            let difference = Self.meanDifference(plain, hidden)
            print("Ollo tests: excluded \(target.app); capture changed by \(difference)")

            #expect(plain.width == hidden.width && plain.height == hidden.height)
            #expect(
                difference > 4,
                "excluding \(target.app) did not change the capture"
            )
        }

        private static func meanDifference(_ a: CGImage, _ b: CGImage) -> Double {
            func pixels(_ image: CGImage) -> [UInt8] {
                let width = 128, height = 80
                var buffer = [UInt8](repeating: 0, count: width * height * 4)
                buffer.withUnsafeMutableBytes { pointer in
                    let context = CGContext(
                        data: pointer.baseAddress, width: width, height: height,
                        bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                    )
                    context?.interpolationQuality = .low
                    context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                }
                return buffer
            }

            let x = pixels(a), y = pixels(b)
            var total = 0
            for index in 0..<x.count where index % 4 != 3 {
                total += abs(Int(x[index]) - Int(y[index]))
            }
            return Double(total) / Double(x.count * 3 / 4)
        }
    }
}
