// Sources/Ollo/Agent/ConsentStore.swift
import Foundation

/// Programs the user chose to "Always allow", persisted in UserDefaults.
/// Revoking one removes it here; the next request from it prompts again.
struct ConsentStore: @unchecked Sendable {
    static let shared = ConsentStore(defaults: .standard)

    private let defaults: UserDefaults
    private let storageKey = "approvedAgentPrograms"

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var allowed: [String] {
        defaults.stringArray(forKey: storageKey) ?? []
    }

    func isAllowed(_ key: String) -> Bool {
        allowed.contains(key)
    }

    func allow(_ key: String) {
        guard !isAllowed(key) else { return }
        defaults.set(allowed + [key], forKey: storageKey)
    }

    func revoke(_ key: String) {
        defaults.set(allowed.filter { $0 != key }, forKey: storageKey)
    }
}

enum ConsentChoice: Equatable, Sendable {
    case allowOnce
    case always
    case deny
}

enum ConsentOutcome: Equatable, Sendable {
    case allowed
    case denied
    /// The user has not answered yet.
    case pending
}

protocol ConsentGate: Sendable {
    func authorize(client: ClientIdentity, summary: String) async -> ConsentOutcome
}
