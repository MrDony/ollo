// Sources/Ollo/Agent/AgentService.swift
import CoreGraphics
import Foundation
import ImageIO

/// Turns one JSON request line from an AI client into one JSON response.
/// Order: decode, validate, identify the client, ask for consent, then act.
struct AgentService: Sendable {
    let backend: any AgentBackend
    let consent: any ConsentGate
    let identify: @Sendable (PeerInfo, String?) -> ClientIdentity
    /// Called after a successful capture so the user can be told about it.
    let didCapture: @Sendable (URL, String, ClientIdentity) -> Void
    /// Apps AI programs may not see. Read for every request, so Settings changes apply at once.
    var blocked: @Sendable () -> AppDenylist = { .none }
    var audit: any AuditLog = NoAuditLog()
    var sharedScreenshot: @Sendable () -> URL? = { nil }

    func process(_ line: Data, peer: PeerInfo) async -> Data {
        let response = await respond(to: line, peer: peer)

        if let data = try? AgentJSON.makeEncoder().encode(response) {
            return data
        }

        return Data(
            #"{"ok":false,"error":{"code":"internal_error","message":"Could not encode the response."}}"#
                .utf8
        )
    }

    private func respond(to line: Data, peer: PeerInfo) async -> AgentResponse {
        let request: AgentRequest

        do {
            request = try AgentJSON.makeDecoder().decode(AgentRequest.self, from: line)
        } catch {
            return .failure(
                AgentError(.invalidRequest, "The request is not valid JSON for Ollo.")
            )
        }

        if let problem = request.validate() {
            return .failure(problem)
        }

        let client = identify(peer, request.clientName)
        let summary = summary(of: request)

        let response: AgentResponse

        switch await consent.authorize(client: client, summary: summary) {
        case .allowed:
            response = await execute(request, client: client)

        case .denied:
            response = .failure(AgentError(.consentDenied, "The user denied this request."))

        case .pending:
            response = .failure(
                AgentError(.consentPending, "The user has not answered Ollo's prompt yet.")
            )
        }

        audit.record(
            AuditEntry(
                time: Date(),
                client: client.displayName,
                program: client.key,
                command: request.command.rawValue,
                detail: response.capture?.description ?? summary,
                outcome: response.ok ? "ok" : (response.error?.code.rawValue ?? "error"),
                path: response.capture?.path
            )
        )

        return response
    }

    private func execute(_ request: AgentRequest, client: ClientIdentity) async -> AgentResponse {
        let denylist = blocked()

        do {
            switch request.command {
            case .listDisplays:
                return .displays(try await backend.displays())

            case .listWindows:
                // Blocked apps are not listed at all, so their titles stay private too.
                let windows = try await backend.windows().filter { !denylist.isBlocked($0) }
                return .windows(windows)

            case .capture:
                return .capture(try await capture(request, client: client, denylist: denylist))

            case .shared:
                return .capture(try shared(request, client: client))
            }
        } catch {
            return .failure(AgentErrorMapper.map(error))
        }
    }

    // MARK: - Capture

    private func capture(
        _ request: AgentRequest,
        client: ClientIdentity,
        denylist: AppDenylist
    ) async throws -> CaptureResult
    {
        // validate() guarantees a target for capture.
        guard let target = request.target else {
            throw AgentError(.invalidRequest, "capture needs a target.")
        }

        let image: CGImage
        let description: String

        switch target.kind {
        case .window:
            let everything = try await backend.windows()
            let windows = everything.filter { !denylist.isBlocked($0) }
            let query = WindowQuery(windowId: target.windowId, app: target.app, title: target.title)

            let match = WindowMatcher.match(query, in: windows)

            // Say why, rather than "not found", when the request names a blocked app.
            if match == .notFound,
                WindowMatcher.match(query, in: everything.filter { denylist.isBlocked($0) })
                    != .notFound
            {
                throw AgentError(
                    .targetBlocked,
                    "That window belongs to an app AI programs are not allowed to capture."
                )
            }

            switch match {
            case .found(let window):
                do {
                    image = try await backend.captureWindow(id: window.id)
                } catch {
                    throw Self.explainOffScreenFailure(error, window: window)
                }

                description = "\(window.app): \(window.title)"

            case .notFound:
                throw AgentError(.notFound, "No window matches that request.")

            case .ambiguous(let matches):
                let list = matches.prefix(8)
                    .map { "\($0.id) = \($0.app): \($0.title)" }
                    .joined(separator: "; ")
                throw AgentError(
                    .ambiguousTarget,
                    "\(matches.count) windows match: \(list)"
                )
            }

        case .display:
            image = try await backend.captureDisplay(id: target.displayId, excluding: denylist)
            description = "display \(target.displayId.map(String.init) ?? "main")"

        case .region:
            guard
                let x = target.x, let y = target.y,
                let width = target.width, let height = target.height
            else {
                throw AgentError(.invalidRequest, "A region target needs x, y, width and height.")
            }

            image = try await backend.captureRegion(
                displayID: target.displayId,
                rect: CGRect(x: x, y: y, width: width, height: height),
                excluding: denylist
            )
            description = "region \(Int(width))x\(Int(height)) at \(Int(x)),\(Int(y))"
        }

        // ScreenCaptureKit reports success for windows that render nothing.
        if BlankImageDetector.classify(image) == .transparent {
            throw AgentError(.blankCapture, "The capture came back empty: \(description).")
        }

        var output = image

        if let maxDimension = request.maxDimension {
            output = ImageResizer.downscale(image, maxDimension: maxDimension)
        }

        let url = try backend.store(output)

        var result = CaptureResult(
            path: url.path,
            width: output.width,
            height: output.height,
            description: description
        )

        if request.inline == true, let data = try? Data(contentsOf: url) {
            result.imageBase64 = data.base64EncodedString()
        }

        didCapture(url, description, client)

        return result
    }

    /// The picture the user chose to send. They picked it, so the blocked list, which is
    /// about what a program may look at by itself, does not apply.
    private func shared(_ request: AgentRequest, client: ClientIdentity) throws -> CaptureResult {
        guard let url = sharedScreenshot(),
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            var image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            throw AgentError(.nothingShared, "The user has not sent a screenshot.")
        }

        if let maxDimension = request.maxDimension {
            image = ImageResizer.downscale(image, maxDimension: maxDimension)
        }

        let description = "the screenshot you sent"
        var result = CaptureResult(
            path: url.path, width: image.width, height: image.height, description: description)

        if request.inline == true {
            result.imageBase64 = SharedScreenshot.png(image)?.base64EncodedString()
        }

        didCapture(url, description, client)

        return result
    }

    /// macOS cannot always capture a window that is on another desktop or minimized (some
    /// app windows fail with a generic error). Say so, so the caller knows what to do.
    static func explainOffScreenFailure(_ error: Error, window: WindowInfo) -> AgentError {
        let mapped = AgentErrorMapper.map(error)

        guard mapped.code == .captureFailed, !window.isOnScreen else { return mapped }

        return AgentError(
            .captureFailed,
            mapped.message
                + " This window is on another desktop or minimized, which macOS cannot always"
                + " capture. Bring it to the current desktop and retry."
        )
    }

    // MARK: - Consent text

    private func summary(of request: AgentRequest) -> String {
        let strings = AppConfig.shared.agent.consent

        switch request.command {
        case .listWindows:
            return strings.summaryListWindows

        case .listDisplays:
            return strings.summaryListDisplays

        case .shared:
            return strings.summaryShared

        case .capture:
            switch request.target?.kind {
            case .window:
                let target = request.target
                let label =
                    [target?.app, target?.title, target?.windowId.map { "#\($0)" }]
                    .compactMap { $0 }
                    .joined(separator: " · ")

                return String(format: strings.summaryCaptureWindow, label)

            case .region:
                return strings.summaryCaptureRegion

            case .display, .none:
                return strings.summaryCaptureDisplay
            }
        }
    }
}
