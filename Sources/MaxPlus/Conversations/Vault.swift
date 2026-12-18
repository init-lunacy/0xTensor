import AppKit
import CryptoKit
import PDFKit
import Security
import UniformTypeIdentifiers

/// Keep one key in this user's Keychain. Losing access must never replace an existing library.
enum VaultKey {
    static func read(create: Bool) throws -> SymmetricKey {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "local.heretic.MaxPlus.Studio35.archive",
            kSecAttrAccount as String: "native-v1",
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(
            query.merging([kSecReturnData as String: true]) { a, _ in a } as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data, data.count == 32 {
            return SymmetricKey(data: data)
        }
        guard status == errSecItemNotFound, create else {
            throw AppFailure(
                "Unable to unlock your history. Check access to your login keychain and try again.")
        }
        let key = SymmetricKey(size: .bits256)
        var attrs = query
        attrs[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let save = SecItemAdd(attrs as CFDictionary, nil)
        guard save == errSecSuccess else {
            throw AppFailure("Could not create the Max Plus key in your login keychain (\(save)).")
        }
        return key
    }
}

/// All file writes run in one serial isolation domain. Commit the index before collecting unused blobs.
actor Vault {
    let folder: URL
    private var key: SymmetricKey?
    private var loaded = false
    private var known: Set<UUID> = []
    private var index: URL { folder.appendingPathComponent("Library.v1") }
    init(
        folder: URL = StudioFiles.root, key: SymmetricKey? = nil
    ) {
        self.folder = folder
        self.key = key
    }
    private func blob(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".asset") }
    private func open(_ url: URL) throws -> Data {
        guard let key else { throw AppFailure("History is locked.") }
        return try AES.GCM.open(
            AES.GCM.SealedBox(combined: Data(contentsOf: url)), using: key,
            authenticating: Data(url.lastPathComponent.utf8))
    }
    private func seal(_ bytes: Data, to url: URL) throws {
        guard let key,
            let data = try AES.GCM.seal(
                bytes, using: key, authenticating: Data(url.lastPathComponent.utf8)
            ).combined
        else { throw AppFailure("Unable to secure the file.") }
        try data.write(to: url, options: .atomic)
    }
    func load() throws -> Library {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let exists = FileManager.default.fileExists(atPath: index.path)
        // Studio and temporary chats need no archive key on a fresh installation.
        // An existing encrypted library must always unlock before any mutation.
        if exists && key == nil { key = try VaultKey.read(create: false) }
        var result = exists ? try JSONDecoder().decode(Library.self, from: open(index)) : Library()
        guard result.version == 1 else {
            throw AppFailure("A newer Max Plus version is required to open this history.")
        }
        result.recover()
        known = result.blobIDs
        loaded = true
        return result
    }
    func save(_ library: Library, adding uploads: [Upload] = []) throws {
        guard loaded else { throw AppFailure("History is not open.") }
        if key == nil {
            guard !FileManager.default.fileExists(atPath: index.path) else {
                throw AppFailure("A library appeared in another session. Reopen Max Plus before saving.")
            }
            key = try VaultKey.read(create: true)
        }
        let live = library.blobIDs
        for u in uploads where live.contains(u.id) { try seal(u.data, to: blob(u.id)) }
        for id in live.subtracting(known) where !FileManager.default.fileExists(atPath: blob(id).path) {
            throw AppFailure("An attachment is missing. Please attach the file again.")
        }
        try seal(JSONEncoder().encode(library), to: index)
        for id in known.subtracting(live) { try? FileManager.default.removeItem(at: blob(id)) }
        known = live
    }
    func data(for id: UUID) throws -> Data { try open(blob(id)) }
}

enum FileLoader {
    static func load(_ url: URL) throws -> Upload {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0, size <= 64 << 20 else {
            throw AppFailure("Choose a nonempty image up to 32 MB or PDF up to 64 MB.")
        }
        return try validate(Data(contentsOf: url), name: url.lastPathComponent)
    }
    static func validate(_ bytes: Data, name: String) throws -> Upload {
        if bytes.starts(with: Data("%PDF-".utf8)) {
            guard bytes.count <= 64 << 20, let doc = PDFDocument(data: bytes), !doc.isLocked,
                (1...64).contains(doc.pageCount)
            else {
                throw AppFailure("Use an unlocked PDF with up to 64 pages and 64 MB.")
            }
            return Upload(
                file: Attachment(name: name, mime: "application/pdf", bytes: bytes.count), data: bytes)
        }
        guard bytes.count <= 32 << 20, let src = CGImageSourceCreateWithData(bytes as CFData, nil),
            let uti = CGImageSourceGetType(src), let type = UTType(uti as String),
            type.conforms(to: .image),
            let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
            let w = props[kCGImagePropertyPixelWidth] as? Int,
            let h = props[kCGImagePropertyPixelHeight] as? Int,
            w > 0, h > 0, max(w, h) / min(w, h) < 200, w <= (type == .jpeg ? 67_108_864 : 33_554_432) / h
        else {
            throw AppFailure("This image can't be read or is too large. Try a smaller PNG or JPEG.")
        }
        if type == .jpeg || type == .png, let mime = type.preferredMIMEType {
            return Upload(file: Attachment(name: name, mime: mime, bytes: bytes.count), data: bytes)
        }
        guard let image = CGImageSourceCreateImageAtIndex(src, 0, nil),
            let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
            data.count <= 32 << 20
        else {
            throw AppFailure("Couldn't convert this image. Try a PNG or JPEG.")
        }
        return Upload(file: Attachment(name: name, mime: "image/png", bytes: data.count), data: data)
    }
}
