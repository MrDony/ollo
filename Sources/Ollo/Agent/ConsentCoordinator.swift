// Sources/Ollo/Agent/ConsentCoordinator.swift
import AppKit
import SwiftUI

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
    private var window: ConsentPromptWindow?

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

        let prompt: Task<ConsentChoice, Never>

        if let existing = inflight[client.key] {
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
                case .always: self.store.allow(client.key)
                case .deny: self.recentDenials[client.key] = Date()
                case .allowOnce: break
                }

                self.inflight[client.key] = nil
                return choice
            }

            inflight[client.key] = prompt
            queueTail = Task { _ = await prompt.value }
        }

        guard let choice = await Race.firstResult(of: prompt, timeout: Self.answerTimeout) else {
            return .pending
        }

        return choice == .deny ? .denied : .allowed
    }

    private func isApproved(_ client: ClientIdentity) -> Bool {
        store.isAllowed(client.key) || client.legacyKeys.contains(where: store.isAllowed)
    }

    private func present(client: ClientIdentity, summary: String) async -> ConsentChoice {
        await withCheckedContinuation { continuation in
            let window = ConsentPromptWindow(client: client, summary: summary) { [weak self] choice in
                self?.window?.orderOut(nil)
                self?.window = nil
                continuation.resume(returning: choice)
            }

            self.window = window
            window.present()
        }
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

// MARK: - Prompt window

@MainActor
private final class ConsentPromptWindow: NSPanel {
    init(
        client: ClientIdentity,
        summary: String,
        onChoice: @escaping (ConsentChoice) -> Void
    ) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let host = NSHostingView(
            rootView: ConsentPromptView(client: client, summary: summary, onChoice: onChoice)
        )
        contentView = host
        setContentSize(host.fittingSize)
    }

    override var canBecomeKey: Bool { true }

    func present() {
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            setFrameOrigin(
                NSPoint(
                    x: frame.midX - self.frame.width / 2,
                    y: frame.midY - self.frame.height / 2 + frame.height * 0.12
                )
            )
        }

        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}

private struct ConsentPromptView: View {
    let client: ClientIdentity
    let summary: String
    let onChoice: (ConsentChoice) -> Void

    private var strings: AgentConsentSettings {
        AppConfig.shared.agent.consent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.62, green: 0.57, blue: 1.0),
                                    Color(red: 0.37, green: 0.36, blue: 0.91),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    Image(systemName: "viewfinder")
                        .font(.system(size: 18, weight: .semibold))
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 3) {
                    Text(String(format: strings.title, client.displayName))
                        .font(.system(size: 15, weight: .semibold))

                    Text(strings.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(summary)
                    .font(.system(size: 13, weight: .medium))

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(strings.programLabel): \(client.key)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(2)
                        .truncationMode(.middle)

                    if let reported = client.reportedName {
                        Text(String(format: strings.reportedAs, reported))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))

            HStack(spacing: 8) {
                Spacer()

                Button(strings.deny) { onChoice(.deny) }
                    .buttonStyle(PromptButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)

                Button(strings.alwaysAllow) { onChoice(.always) }
                    .buttonStyle(PromptButtonStyle(kind: .secondary))

                Button(strings.allowOnce) { onChoice(.allowOnce) }
                    .buttonStyle(PromptButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(Color(red: 0.075, green: 0.078, blue: 0.095))
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .stroke(.white.opacity(0.1), lineWidth: 1)
        }
        .preferredColorScheme(.dark)
    }
}

private struct PromptButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }

    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(
                kind == .primary
                    ? Color(red: 0.45, green: 0.42, blue: 0.93).opacity(configuration.isPressed ? 0.75 : 1)
                    : Color.white.opacity(configuration.isPressed ? 0.12 : 0.07),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(
                        kind == .primary
                            ? Color(red: 0.62, green: 0.57, blue: 1.0).opacity(0.9)
                            : Color.white.opacity(0.12),
                        lineWidth: 1
                    )
            }
            .contentShape(Rectangle())
    }
}
