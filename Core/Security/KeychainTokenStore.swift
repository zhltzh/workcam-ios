// WORKCAM PRODUCT SOURCE - C05: the Keychain device-token store.
// Windows-owned product file.
//
// The token IS a credential: Keychain with device-only
// accessibility, never UserDefaults, never plaintext files.
// XCODE_PENDING: Security framework on device; the contract and
// error handling are product source.

import Foundation
import Security

enum KeychainTokenStore {
    private static let service = "com.example.workcam.dev.token"
    private static let account = "device-token"

    /// Load the device token (nil when not enrolled).
    static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(
            query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let token = String(data: data,
                                 encoding: .utf8) else {
            return nil
        }
        return token
    }

    /// Persist the token after a successful enrollment.
    static func save(_ token: String) -> Bool {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)   // rotate: replace
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String:
                kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        return SecItemAdd(add as CFDictionary, nil)
            == errSecSuccess
    }

    /// Clear the stored credential (enrollment revoked / logout).
    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
