import Foundation
import Security

/// APIキーを iCloud Keychain に安全に保存するための薄いラッパー。
/// CloudKit には同期させない（APIキーはレコードではなく iCloud Keychain 経由で端末間共有）。
enum KeychainKey: String {
    case geminiAPIKey  = "gemini_api_key"
    case xBearerToken  = "x_bearer_token"
}

struct KeychainService {
    static let service = "com.example.XPostManager.APIKeys"

    static func save(_ value: String, for key: KeychainKey) {
        let data = Data(value.utf8)

        // 既存を消してから保存する（upsert を避け原子的に）。
        delete(key)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecValueData as String: data,
            // iCloud Keychain で複数端末間同期する。
            kSecAttrSynchronizable as String: kCFBooleanTrue as Any,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        SecItemAdd(query as CFDictionary, nil)
    }

    static func load(_ key: KeychainKey) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecReturnData as String: kCFBooleanTrue as Any,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }

    static func delete(_ key: KeychainKey) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func exists(_ key: KeychainKey) -> Bool {
        guard let value = load(key) else { return false }
        return !value.isEmpty
    }
}
