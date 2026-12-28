import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Ollo

/// Synthetic images and fakes shared by the agent tests.
enum TestImages {
    static func make(
        width: Int = 200,
        height: Int = 120,
        draw: (CGContext) -> Void
    ) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        draw(context)
        return context.makeImage()!
    }

    /// Two colours, so it is neither transparent nor uniform.
    static func content(width: Int = 200, height: Int = 120) -> CGImage {
        make(width: width, height: height) {
            $0.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            $0.fill(CGRect(x: 0, y: 0, width: width, height: height))
            $0.setFillColor(CGColor(red: 0.2, green: 0.3, blue: 0.9, alpha: 1))
            $0.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        }
    }

    static func transparent(width: Int = 200, height: Int = 120) -> CGImage {
        make(width: width, height: height) { _ in }
    }

    static func writePNG(_ image: CGImage) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ollo-test-\(UUID().uuidString).png")
        let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil
        )!
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return url
    }

    static func pixelSize(of url: URL) -> (width: Int, height: Int)? {
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int
        else {
            return nil
        }

        return (width, height)
    }
}

final class Recorder<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Value] = []

    func add(_ value: Value) {
        lock.lock()
        items.append(value)
        lock.unlock()
    }

    var all: [Value] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}

final class FakeBackend: AgentBackend, @unchecked Sendable {
    var format = ImageFormat.png
    var windowList: [WindowInfo] = []
    var displayList: [DisplayInfo] = []
    var image: CGImage = TestImages.content()
    var failure: Error?
    /// Fails only the capture calls, not listing.
    var captureFailure: Error?

    let calls = Recorder<String>()
    let storedFiles = Recorder<URL>()
    /// The denylist each display or region capture was asked to leave out.
    let exclusions = Recorder<AppDenylist>()

    func displays() async throws -> [DisplayInfo] {
        calls.add("displays")
        if let failure { throw failure }
        return displayList
    }

    func windows() async throws -> [WindowInfo] {
        calls.add("windows")
        if let failure { throw failure }
        return windowList
    }

    func captureWindow(id: UInt32) async throws -> CGImage {
        calls.add("captureWindow \(id)")
        if let failure { throw failure }
        if let captureFailure { throw captureFailure }
        return image
    }

    func captureDisplay(id: UInt32?, excluding blocked: AppDenylist) async throws -> CGImage {
        calls.add("captureDisplay \(id.map(String.init) ?? "main")")
        exclusions.add(blocked)
        if let failure { throw failure }
        return image
    }

    func captureRegion(
        displayID: UInt32?,
        rect: CGRect,
        excluding blocked: AppDenylist
    ) async throws -> CGImage {
        calls.add("captureRegion \(Int(rect.width))x\(Int(rect.height))")
        exclusions.add(blocked)
        if let failure { throw failure }
        return image
    }

    func store(_ image: CGImage) throws -> URL {
        var url = try TestImages.writePNG(image)
        if format == .jpeg {
            try? FileManager.default.removeItem(at: url)
            url = url.deletingPathExtension().appendingPathExtension("jpg")
            guard format.write(image, to: url) else { throw CocoaError(.fileWriteUnknown) }
        }
        storedFiles.add(url)
        return url
    }

    func cleanUp() {
        for url in storedFiles.all { try? FileManager.default.removeItem(at: url) }
    }
}

final class FakeConsent: ConsentGate, @unchecked Sendable {
    var outcome: ConsentOutcome = .allowed
    let asked = Recorder<String>()
    /// The name each client reported for itself.
    let reportedNames = Recorder<String>()

    func authorize(client: ClientIdentity, summary: String) async -> ConsentOutcome {
        asked.add(summary)
        reportedNames.add(client.reportedName ?? "-")
        return outcome
    }
}

enum TestWindows {
    static func window(
        _ id: UInt32, _ app: String, _ title: String, onScreen: Bool = true
    ) -> WindowInfo {
        WindowInfo(
            id: id, app: app, bundleId: nil, title: title, isOnScreen: onScreen,
            frame: AgentFrame(x: 0, y: 0, width: 800, height: 600)
        )
    }
}

final class MemoryAuditLog: AuditLog, @unchecked Sendable {
    let entries = Recorder<AuditEntry>()

    func record(_ entry: AuditEntry) {
        entries.add(entry)
    }
}

/// A denylist the test can change between requests.
final class MutableDenylist: @unchecked Sendable {
    private let lock = NSLock()
    private var current: AppDenylist

    init(_ list: AppDenylist = .none) {
        current = list
    }

    var value: AppDenylist {
        get {
            lock.lock()
            defer { lock.unlock() }
            return current
        }
        set {
            lock.lock()
            current = newValue
            lock.unlock()
        }
    }
}

func makeService(
    backend: FakeBackend,
    consent: FakeConsent,
    captures: Recorder<String>? = nil,
    blocked: AppDenylist = .none,
    denylist: MutableDenylist? = nil,
    audit: (any AuditLog)? = nil
) -> AgentService {
    AgentService(
        backend: backend,
        consent: consent,
        identify: { _, reportedName in
            ClientIdentity(
                displayName: "claude", key: "/usr/local/bin/claude", reportedName: reportedName
            )
        },
        didCapture: { _, description, client in
            captures?.add("\(client.displayName): \(description)")
        },
        blocked: { denylist?.value ?? blocked },
        audit: audit ?? NoAuditLog()
    )
}

func send(_ service: AgentService, _ json: String) async throws -> AgentResponse {
    let data = await service.process(
        Data(json.utf8),
        peer: PeerInfo(pid: 123, uid: geteuid())
    )
    return try AgentJSON.makeDecoder().decode(AgentResponse.self, from: data)
}

/// Runs blocking work (socket reads, waiting for a process) on a plain GCD thread.
/// Blocking inside an async test occupies one of the few Swift concurrency threads, and
/// when enough tests do that at once the server they are waiting for can never run.
func offPool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { continuation in
        DispatchQueue.global().async { continuation.resume(returning: work()) }
    }
}

/// Parent suite for tests that launch `ollo-cli`. Launching processes concurrently can
/// leak one test's pipe ends into another test's child, so these run one at a time.
@Suite("Subprocess (ollo-cli)", .serialized)
enum Subprocess {}

private final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    var value: Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

struct ProcessResult {
    let status: Int32
    let output: Data
    let timedOut: Bool

    var text: String {
        String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Runs `executable`, optionally feeding `input` on stdin and then closing it.
///
/// Output is collected as it arrives instead of waiting for end of file, and a watchdog
/// terminates a process that does not exit, so a stuck child fails its test rather than
/// hanging the whole run.
func runProcess(
    _ executable: URL,
    arguments: [String],
    environment: [String: String],
    input: Data? = nil,
    timeout: TimeInterval = 30
) async throws -> ProcessResult {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.environment = environment

    let stdout = Pipe()
    process.standardOutput = stdout
    process.standardError = stdout

    let stdin = Pipe()
    process.standardInput = stdin

    let collected = Collected()
    stdout.fileHandleForReading.readabilityHandler = { handle in
        let chunk = handle.availableData

        if chunk.isEmpty {
            handle.readabilityHandler = nil
        } else {
            collected.append(chunk)
        }
    }

    let timedOut = Collected()

    return try await withCheckedThrowingContinuation { continuation in
        process.terminationHandler = { finished in
            // Let the handler drain what the process wrote just before it exited.
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
                stdout.fileHandleForReading.readabilityHandler = nil
                continuation.resume(
                    returning: ProcessResult(
                        status: finished.terminationStatus,
                        output: collected.value,
                        timedOut: !timedOut.value.isEmpty
                    )
                )
            }
        }

        do {
            try process.run()
        } catch {
            continuation.resume(throwing: error)
            return
        }

        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            if process.isRunning {
                timedOut.append(Data([1]))
                process.terminate()
            }
        }

        DispatchQueue.global().async {
            if let input { stdin.fileHandleForWriting.write(input) }
            try? stdin.fileHandleForWriting.close()
        }
    }
}
