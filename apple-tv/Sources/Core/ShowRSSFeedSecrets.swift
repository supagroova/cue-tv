import Foundation
import Security

nonisolated enum ShowRSSFeedSecrets {
    private static func query(_ id: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "CueTV.showRSS",
         kSecAttrAccount as String: id.uuidString,
         kSecAttrSynchronizable as String: false]
    }

    static func store(_ url: URL, for id: UUID) throws {
        var attributes = query(id)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        attributes[kSecValueData as String] = Data(url.absoluteString.utf8)
        guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else {
            throw ShowRSSFeed.Failure.unavailable
        }
    }

    static func read(_ id: UUID) throws -> URL {
        var attributes = query(id)
        attributes[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(attributes as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let value = String(data: data, encoding: .utf8),
              let url = URL(string: value), ShowRSSFeed.accepts(url), ShowRSSFeed.isPersonal(url) else {
            throw ShowRSSFeed.Failure.unavailable
        }
        return url
    }

    static func remove(_ id: UUID) throws {
        let status = SecItemDelete(query(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ShowRSSFeed.Failure.unavailable
        }
    }
}
