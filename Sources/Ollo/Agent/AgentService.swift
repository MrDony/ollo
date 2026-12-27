// Sources/Ollo/Agent/AgentService.swift
import CoreGraphics
import Foundation

/// Turns one JSON request line from an AI client into one JSON response.
/// Order: decode, validate, identify the client, ask for consent, then act.
struct AgentService: Sendable {
    let backend: any AgentBackend
    let consent: any ConsentGate
    let identify: @Sendable (PeerInfo, String?) -> ClientIdentity
    /// Called after a successful capture so the user can be told about it.
    let didCapture: @Sendable (URL, String, ClientIdentity) -> Void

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

        switch await consent.authorize(client: client, summary: summary(of: request)) {
        case .allowed:
            break
        case .denied:
            return .failure(AgentError(.consentDenied, "The user denied this request."))
        case .pending:
            return .failure(
                AgentError(.consentPending, "The user has not answered Ollo's prompt yet.")
            )
        }

        do {
            switch request.command {
            case .listDisplays:
                return .displays(try await backend.displays())

            case .listWindows:
                return .windows(try await backend.windows())

            case .capture:
                return .capture(try await capture(request, client: client))
            }
        } catch {
            return .failure(AgentErrorMapper.map(error))
        }
    }

    // MARK: - Capture

    private func capture(_ request: AgentRequest, client: ClientIdentity) async throws
        -> CaptureResult
    {
        // validate() guarantees a target for capture.
        guard let target = request.target else {
            throw AgentError(.invalidRequest, "capture needs a target.")
        }

        let image: CGImage
        let description: String

        switch target.kind {
        case .window:
            let windows = try await backend.windows()
            let query = WindowQuery(windowId: target.windowId, app: target.app, title: target.title)

            switch WindowMatcher.match(query, in: windows) {
            case .found(let window):
                image = try await backend.captureWindow(id: window.id)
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
            image = try await backend.captureDisplay(id: target.displayId)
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
                rect: CGRect(x: x, y: y, width: width, height: height)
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

    // MARK: - Consent text

    private func summary(of request: AgentRequest) -> String {
        let strings = AppConfig.shared.agent.consent

        switch request.command {
        case .listWindows:
            return strings.summaryListWindows

        case .listDisplays:
            return strings.summaryListDisplays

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
