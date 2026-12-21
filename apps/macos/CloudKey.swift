import Foundation
import Security

/// The Anthropic API key, kept only in the Keychain. It is written once from the Settings field, never shown
/// again, never logged and never written to disk or preferences. Tests inject a fake and never use this type.
protocol CloudKeyStore: CloudKeyProvider {
    func save(_ key: String) throws
    func remove() throws
}

enum CloudKeyFailure: Error { case invalid, unavailable(OSStatus) }

final class KeychainCloudKey: CloudKeyStore, @unchecked Sendable {
    private let service = "co.nunik.proxa.local.cloud"
    private let account = "anthropic-api-key-v1"

    private func query(protected: Bool) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false]
        if protected { q[kSecUseDataProtectionKeychain as String] = true }
        return q
    }

    /// Asks about the item without reading its secret, so checking never prompts or exposes anything.
    var exists: Bool {
        for protected in [true, false] {
            var q = query(protected: protected)
            q[kSecReturnAttributes as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess { return true }
        }
        return false
    }

    func read() -> String? {
        for protected in [true, false] {
            var q = query(protected: protected)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
                  let key = String(data: data, encoding: .utf8), CloudKeyShape.valid(key) else { continue }
            return key
        }
        return nil
    }

    func save(_ key: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CloudKeyShape.valid(trimmed) else { throw CloudKeyFailure.invalid }
        try remove()
        let bytes = Data(trimmed.utf8)
        // The data protection keychain first, as the memory key does. An ad hoc signed build gets
        // errSecMissingEntitlement there and falls back to the login keychain.
        var add = query(protected: true)
        add[kSecValueData as String] = bytes
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        add[kSecAttrLabel as String] = "Proxa cloud planner key"
        var result = SecItemAdd(add as CFDictionary, nil)
        if result == errSecMissingEntitlement {
            var plain = query(protected: false)
            plain[kSecValueData as String] = bytes
            plain[kSecAttrLabel as String] = "Proxa cloud planner key"
            result = SecItemAdd(plain as CFDictionary, nil)
        }
        guard result == errSecSuccess else { throw CloudKeyFailure.unavailable(result) }
    }

    func remove() throws {
        for protected in [true, false] {
            let status = SecItemDelete(query(protected: protected) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound || (protected && status == errSecMissingEntitlement)
            else { throw CloudKeyFailure.unavailable(status) }
        }
    }
}
