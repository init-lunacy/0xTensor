import Foundation
import Security

enum DeviceCredential {
    enum Failure: Error { case unavailable }

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "io.github.init-lunacy.0xtensor.companion",
         kSecAttrAccount as String: "paired-device-v1",
         kSecAttrSynchronizable as String: false]
    }

    static func load() throws -> PhoneGrant? {
        var request = query
        request[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else { throw Failure.unavailable }
        let grant = try JSONDecoder().decode(PhoneGrant.self, from: data)
        guard grant.secret.count == 32 else { throw Failure.unavailable }
        return grant
    }

    static func save(_ grant: PhoneGrant) throws {
        var item = query
        item[kSecValueData as String] = try JSONEncoder().encode(grant)
        #if os(iOS)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        #else
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        #endif
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw Failure.unavailable }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.unavailable }
    }
}
