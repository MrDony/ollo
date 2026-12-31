// Sources/Ollo/Agent/ConsentCoordinator.swift
import AppKit

/// Asks the user before an AI client may use Ollo. Programs the user chose to
/// "Always allow" skip the prompt. Prompts appear one at a time, in their own
/// small window, so they work while the launcher is closed.
@MainActor
final class ConsentCoordinator: ConsentGate {
    static let shared = ConsentCoordinator()

    /// How long a request waits for an answer before reporting `consent_pending`.
    static let answerTimeout: TimeInterval = 60
    /// After a denial, the same program is refused without prompting for this long.
    static let denialCooldown: TimeInterval = 30

    private let store: ConsentStore
    private var inflight: [String: Task<ConsentChoice, Never>] = [:]
    private var queueTail: Task<Void, Never> = Task {}
    private var recentDenials: [String: Date] = [:]
    private var window: OlloDialogPanel?

    init(store: ConsentStore = .shared) {
        self.store = store
    }

    func authorize(client: ClientIdentity, summary: String) async -> ConsentOutcome {
        if isApproved(client) { return .allowed }

        if let denied = recentDenials[client.key],
            Date().timeIntervalSince(denied) < Self.denialCooldown
        {
            return .denied
        }

        // Requests share a prompt only if they are surely the same program.
        let sharing = client.canRemember ? client.key : "\(client.key) \(client.pid)"
        let prompt: Task<ConsentChoice, Never>

        if let existing = inflight[sharing] {
            // Requests from the same program share one prompt.
            prompt = existing
        } else {
            let previous = queueTail

            prompt = Task { @MainActor in
                await previous.value

                // It may have been approved while this prompt waited in line.
                if self.isApproved(client) { return .allowOnce }

                let choice = await self.present(client: client, summary: summary)

                switch choice {
                case .always: if client.canRemember { self.store.allow(client.key) }
                case .deny: self.recentDenials[client.key] = Date()
                case .allowOnce: break
                }

                self.inflight[sharing] = nil
                return choice
            }

            inflight[sharing] = prompt
            queueTail = Task { _ = await prompt.value }
        }

        guard let choice = await Race.firstResult(of: prompt, timeout: Self.answerTimeout) else {
            return .pending
        }

        return choice == .deny ? .denied : .allowed
    }

    private func isApproved(_ client: ClientIdentity) -> Bool {
        client.canRemember && store.isAllowed(client.key)
    }

    private func present(client: ClientIdentity, summary: String) async -> ConsentChoice {
        await withCheckedContinuation { continuation in
            let panel = OlloDialogPanel(
                dialog: Self.dialog(client: client, summary: summary)
            ) { [weak self] index in
                // Answered once: a second press finds no window.
                guard let self, let window = self.window else { return }
                window.orderOut(nil)
                self.window = nil
                continuation.resume(returning: Self.choices(for: client)[index])
            }

            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window = panel
            panel.centreOnScreen()
            panel.makeKeyAndOrderFront(nil)
            panel.orderFrontRegardless()
            panel.arm()
        }
    }

    /// How long the prompt ignores keys and clicks after appearing, so that typing meant
    /// for another program cannot answer it.
    static let armingDelay: TimeInterval = 1

    /// In the order of the dialog's buttons.
    static func choices(for client: ClientIdentity) -> [ConsentChoice] {
        client.canRemember ? [.allowOnce, .always, .deny] : [.allowOnce, .deny]
    }

    static func dialog(client: ClientIdentity, summary: String) -> OlloDialog {
        let strings = AppConfig.shared.agent.consent
        let program = client.key.components(separatedBy: ClientIdentity.hashMarker)[0]
        var detail = [summary, "\(strings.programLabel): \(program)"]
        if let reported = client.reportedName {
            detail.append(String(format: strings.reportedAs, reported))
        }

        let choices = choices(for: client)
        let actions = choices.map { choice -> OlloDialog.Action in
            switch choice {
            case .allowOnce: .init(label: strings.allowOnce, symbol: "checkmark")
            case .always: .init(label: strings.alwaysAllow, symbol: "checkmark.shield")
            case .deny: .init(label: strings.deny, symbol: "xmark")
            }
        }
        let deny = choices.count - 1

        return OlloDialog(
            title: String(format: strings.title, client.displayName),
            message: strings.subtitle,
            detail: detail,
            actions: actions,
            cancelIndex: deny,
            initialSelection: deny,
            armingDelay: armingDelay)
    }
}

/// Waits for a task, but gives up after a timeout. The task itself keeps running.
enum Race {
    private final class Once<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T?, Never>?

        init(_ continuation: CheckedContinuation<T?, Never>) {
            self.continuation = continuation
        }

        func resume(_ value: T?) {
            lock.lock()
            let pending = continuation
            continuation = nil
            lock.unlock()

            pending?.resume(returning: value)
        }
    }

    static func firstResult<T: Sendable>(
        of task: Task<T, Never>,
        timeout: TimeInterval
    ) async -> T? {
        await withCheckedContinuation { continuation in
            let once = Once(continuation)

            Task { once.resume(await task.value) }

            Task {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                once.resume(nil)
            }
        }
    }
}
