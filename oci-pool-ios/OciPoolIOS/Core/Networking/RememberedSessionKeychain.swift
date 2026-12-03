import Foundation
import Security

/// 每个服务端独立保存免登令牌；不随备份迁移到其他设备，仅解锁后可读。
final class RememberedSessionKeychain {
    private let service = "com.nodewebzsz.ocipool.ios.remembered-sessions"

    private func query(for serverURL: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverURL
        ]
    }

    func load(for serverURL: String) -> Data? {
        var query = query(for: serverURL)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    @discardableResult
    func save(_ data: Data, for serverURL: String) -> Bool {
        let query = query(for: serverURL)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        return SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil) == errSecSuccess
    }

    func remove(for serverURL: String) {
        SecItemDelete(query(for: serverURL) as CFDictionary)
    }
}
