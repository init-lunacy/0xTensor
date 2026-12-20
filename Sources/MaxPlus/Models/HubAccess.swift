import Foundation
import Security

/// Only an explicit account connection touches the HF credential. No app-group sharing.
@MainActor enum HubAccess {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "io.github.init-lunacy.0xtensor.huggingface",
        kSecAttrAccount as String: "read",
    ]
    static func read() throws -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else {
            throw AppFailure("Keychain could not read the Hugging Face token.")
        }
        return String(decoding: data, as: UTF8.self)
    }
    static func save(_ input: String) throws {
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.hasPrefix("hf_"), (10...512).contains(token.count),
            token.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") })
        else {
            throw AppFailure("Enter a Hugging Face read token beginning with hf_.")
        }
        let update: [String: Any] = [
            kSecValueData as String: Data(token.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(update) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw AppFailure("Couldn’t save the token in Keychain.") }
    }
    static func forget() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AppFailure("Couldn’t remove the token from Keychain.")
        }
    }
}
