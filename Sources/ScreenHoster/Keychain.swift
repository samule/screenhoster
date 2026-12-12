import Foundation
import Security

/// Guarda secretos (client secret, refresh token) en el Llavero de macOS.
enum Keychain {
    private static let service = "com.screenhoster.app"

    static func set(_ value: String?, for key: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(base as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var item = base
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// Client ID y secret del proyecto de Google Cloud (tipo "App de escritorio").
struct OAuthClient {
    let id: String
    let secret: String

    static func load() -> OAuthClient? {
        guard let id = Keychain.get("client_id"), !id.isEmpty,
              let secret = Keychain.get("client_secret"), !secret.isEmpty else { return nil }
        return OAuthClient(id: id, secret: secret)
    }

    func save() {
        Keychain.set(id, for: "client_id")
        Keychain.set(secret, for: "client_secret")
    }
}
