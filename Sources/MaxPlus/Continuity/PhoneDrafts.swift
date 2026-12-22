import CryptoKit
import Foundation

/// Only unsent work belongs here. A receipt refers to the immutable sent revision,
/// never to whatever is currently in the editor.
struct PhoneDrafts: Codable, Equatable {
    struct Delivery: Codable, Equatable {
        let id: UUID
        let source: UUID
        let text: String
    }
    var previous: [UUID: String]?
    var vocabulary: [String: String]?
    var microphoneAllowed: Bool?
    var scratch = UUID()
    var texts: [UUID: String] = [:]
    var dictated: Set<UUID> = []
    var pending: Delivery?
    var lastEditor: UUID?
    var partial: [UUID: String] = [:]

    mutating func change(_ id: UUID, _ text: String) {
        texts[id] = text.isEmpty ? nil : text
        if text.isEmpty { dictated.remove(id) }
    }

    mutating func insertTranscript(_ words: String, in id: UUID, prefix: String? = nil) {
        guard !words.isEmpty else { return }
        let current = texts[id] ?? ""
        // A stale caret can only append. No selected or newly typed text is deleted.
        let before = prefix.flatMap { current.hasPrefix($0) ? $0 : nil } ?? current
        let after = current.dropFirst(before.count)
        let left = before.last?.isWhitespace == false && words.first?.isPunctuation != true ? " " : ""
        let right = after.first?.isLetter == true || after.first?.isNumber == true ? " " : ""
        change(id, before + left + words + right + after)
        partial[id] = nil
        dictated.insert(id)
    }

    mutating func missingReceipt() {
        guard let pending else { return }
        if texts[pending.source] == nil { change(pending.source, pending.text) }
        else if texts[pending.source] != pending.text {
            if previous == nil { previous = [:] }
            previous?[pending.source] = pending.text
        }
        self.pending = nil
    }

    mutating func confirm(_ id: UUID, thread: UUID) -> Bool {
        guard let pending, pending.id == id,
              pending.source == scratch || pending.source == thread else { return false }
        if texts[pending.source] == pending.text {
            change(pending.source, "")
            previous?[pending.source] = nil
        }
        self.pending = nil
        return true
    }
}

/// One small atomic snapshot per pairing. The phone's key never crosses the link.
struct DraftFile {
    let url: URL
    let key: SymmetricKey

    func load() throws -> PhoneDrafts {
        guard FileManager.default.fileExists(atPath: url.path) else { return PhoneDrafts() }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let data = try AES.GCM.open(box, using: key, authenticating: Data(url.lastPathComponent.utf8))
        return try JSONDecoder().decode(PhoneDrafts.self, from: data)
    }

    func save(_ book: PhoneDrafts) throws {
        let bytes = try JSONEncoder().encode(book)
        guard let data = try AES.GCM.seal(bytes, using: key,
            authenticating: Data(url.lastPathComponent.utf8)).combined else { throw CocoaError(.fileWriteUnknown) }
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}

#if os(iOS)
import Security

extension DraftFile {
    static func open(pair: UUID) throws -> Self {
        var root = URL.applicationSupportDirectory.appending(path: "LocalDrafts", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try root.setResourceValues(flags)
        let url = root.appending(path: pair.uuidString)
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "io.github.init-lunacy.0xtensor.drafts",
            kSecAttrAccount as String: pair.uuidString,
            kSecAttrSynchronizable as String: false
        ]
        var result: CFTypeRef?
        var request = query
        request[kSecReturnData as String] = true
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecSuccess, let raw = result as? Data, raw.count == 32 {
            return Self(url: url, key: SymmetricKey(data: raw))
        }
        guard status == errSecItemNotFound, !FileManager.default.fileExists(atPath: url.path) else {
            throw DeviceCredential.Failure.unavailable
        }
        let key = SymmetricKey(size: .bits256)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        query[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else {
            throw DeviceCredential.Failure.unavailable
        }
        return Self(url: url, key: key)
    }

    static func forget(pair: UUID) throws {
        let url = URL.applicationSupportDirectory.appending(path: "LocalDrafts").appending(path: pair.uuidString)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        let status = SecItemDelete([kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "io.github.init-lunacy.0xtensor.drafts",
            kSecAttrAccount as String: pair.uuidString] as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw DeviceCredential.Failure.unavailable }
    }
}
#endif
