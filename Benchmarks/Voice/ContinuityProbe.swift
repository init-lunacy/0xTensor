import Foundation
import CryptoKit

/// One synthetic edit, recovery and placement cycle per line. No user vault,
/// speakers, camera, network, Keychain or production preferences.
@main enum ContinuityProbe {
    static func main() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = DraftFile(url: root.appending(path: "draft"), key: SymmetricKey(size: .bits256))
        let prefix = String(repeating: "Unsent text · ", count: 100)
        while readLine() != nil {
            let start = ProcessInfo.processInfo.systemUptime
            var book = PhoneDrafts()
            let thread = UUID(), id = UUID()
            book.change(thread, prefix + "zero x tensor")
            book.pending = .init(id: id, source: thread, text: book.texts[thread]!)
            try file.save(book)
            var restored = try file.load()
            let edited = LocalEdits.suggest(restored.texts[thread]!, terms: ["zero x tensor": "0xTensor"])
            restored.change(thread, edited)
            guard restored.confirm(id, thread: thread), restored.texts[thread] == prefix + "0xTensor"
            else { throw CocoaError(.fileReadCorruptFile) }
            try file.save(restored)
            guard try file.load() == restored else { throw CocoaError(.fileReadCorruptFile) }
            let saved = ProcessInfo.processInfo.systemUptime
            var detector = TurnDetector(adaptive: true)
            let input = Data(repeating: 25, count: 32000) + Data(repeating: 0, count: 32000)
            guard detector.feed(input, replying: false).count == 2,
                  VoicePlacement.choose(goal: .automatic, headroomMiB: 3000, constrained: false,
                      macPressure: true, nano: true, phonon: true).input else { throw CocoaError(.fileReadCorruptFile) }
            let packet = LiveRequest(session: id, action: .transcript(edited))
            let decoded = try JSONDecoder().decode(LiveRequest.self, from: JSONEncoder().encode(packet))
            guard case .transcript(edited) = decoded.action else { throw CocoaError(.fileReadCorruptFile) }
            let end = ProcessInfo.processInfo.systemUptime
            try FileHandle.standardOutput.write(contentsOf: Data("\((saved-start)*1000) \((end-saved)*1000)\n".utf8))
        }
    }
}
