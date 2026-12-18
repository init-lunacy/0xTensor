import CryptoKit
import Foundation

enum StudioFiles {
    static let root = URL.applicationSupportDirectory.appending(path: "Heretic Max Plus/Studio35")
    static let models = root.appending(path: "Models")
    static func readDocument(_ url: URL, limit: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.readDocument(limit: limit)
    }
    static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64
            && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    static func fingerprint<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return digest(try encoder.encode(value))
    }
}

extension FileHandle {
    /// A short read does not imply EOF. Check one extra byte before accepting a document.
    func readDocument(limit: Int) throws -> Data {
        var data = Data()
        while let chunk = try read(upToCount: min(8192, limit - data.count + 1)), !chunk.isEmpty {
            guard chunk.count <= limit - data.count else { throw AppFailure("Input too large.") }
            data.append(chunk)
        }
        return data
    }
}
