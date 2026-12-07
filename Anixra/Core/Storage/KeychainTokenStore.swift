import Foundation
import Security

enum KeychainTokenStore {
    private static let service = "app.anixra.ios.account"
    private static let account = "anixart-token"
    private static let proxyPasswordAccount = "anixra-proxy-password"

    static func read() -> String? {
        readSecret(account: account)
    }

    static func save(_ token: String) {
        saveSecret(token, account: account)
    }

    static func remove() {
        removeSecret(account: account)
    }

    static func readProxyPassword() -> String? {
        readSecret(account: proxyPasswordAccount)
    }

    static func saveProxyPassword(_ password: String) {
        saveSecret(password, account: proxyPasswordAccount)
    }

    static func removeProxyPassword() {
        removeSecret(account: proxyPasswordAccount)
    }

    private static func readSecret(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func saveSecret(_ value: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    private static func removeSecret(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
