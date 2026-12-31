import Foundation
import Security

/// A short list of strings that other programs must not be able to write for Ollo.
protocol ProtectedList: Sendable {
    func load() -> [String]
    func save(_ values: [String])
}

/// Kept in the login Keychain. macOS lets only the program that made an entry read it, so
/// one planted or altered by another program reads as empty.
///
/// Without an Apple developer team, "the program" means this exact build: an update cannot
/// read what the last version saved. Each build therefore has entries of its own.
struct KeychainList: ProtectedList {
    let name: String
    var service = "dev.ollo.Ollo"

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "\(name).\(Self.build)",
        ]
    }

    func load() -> [String] {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?

        let status = Self.quietly { SecItemCopyMatching(request as CFDictionary, &result) }

        guard status == errSecSuccess, let data = result as? Data else { return [] }

        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    func save(_ values: [String]) {
        guard let data = try? JSONEncoder().encode(values) else { return }

        Self.quietly {
            // Replaced rather than updated, which also repairs an entry another program spoiled.
            SecItemDelete(query as CFDictionary)
            var item = query
            item[kSecValueData as String] = data
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    func remove() {
        Self.quietly { _ = SecItemDelete(query as CFDictionary) }
    }

    /// An entry Ollo may not read must fail, never put up a system password dialog.
    @discardableResult
    private static func quietly<T>(_ work: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }

        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(true) }

        return work()
    }

    private static let lock = NSLock()

    /// The hash of the running code.
    private static let build: String = {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var information: CFDictionary?

        guard
            SecCodeCopySelf([], &code) == errSecSuccess, let code,
            SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
            SecCodeCopySigningInformation(staticCode, [], &information) == errSecSuccess,
            let hash = (information as? [String: Any])?[kSecCodeInfoUnique as String] as? Data
        else { return "unsigned" }

        return hash.map { String(format: "%02x", $0) }.joined()
    }()
}
