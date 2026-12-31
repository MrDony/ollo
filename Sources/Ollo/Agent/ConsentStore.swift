// Sources/Ollo/Agent/ConsentStore.swift
import Foundation

/// Programs the user chose to "Always allow", kept where no other program can add itself.
/// Revoking one removes it here; the next request from it prompts again.
struct ConsentStore: Sendable {
    static let shared: ConsentStore = {
        // Approvals used to be in preferences, which any program can edit. They are
        // dropped, not carried over.
        UserDefaults.standard.removeObject(forKey: "approvedAgentPrograms")
        return ConsentStore(list: KeychainList(name: "approvedAgentPrograms"))
    }()

    private let list: any ProtectedList

    init(list: any ProtectedList) {
        self.list = list
    }

    var allowed: [String] {
        list.load()
    }

    func isAllowed(_ key: String) -> Bool {
        allowed.contains(key)
    }

    func allow(_ key: String) {
        let current = allowed
        guard !current.contains(key) else { return }
        list.save(current + [key])
    }

    func revoke(_ key: String) {
        list.save(allowed.filter { $0 != key })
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
