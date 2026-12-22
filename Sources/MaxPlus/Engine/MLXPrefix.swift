import CryptoKit
import Foundation

/// One process key, one saved thread at a time. Only signed sequence numbers
/// reach the loopback API. Neither the key nor the thread ID goes in a request.
struct MLXPrefix {
    static let preference = "reuseMLXPrefix"
    private let key: SymmetricKey
    private var sequence = 0
    private var thread: UUID?

    init(key: SymmetricKey = .init(size: .bits256)) { self.key = key }

    var launchKey: String {
        key.withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
    }

    private func ticket(_ action: String) -> String {
        let data = Data("\(action):\(sequence)".utf8)
        let mac = HMAC<SHA256>.authenticationCode(for: data, using: key)
        return "\(sequence)." + Data(mac).base64EncodedString()
    }

    mutating func use(_ id: UUID) -> String {
        if thread != id {
            sequence += 1
            thread = id
        }
        return ticket("use")
    }

    mutating func revoke() -> String? {
        guard thread != nil else { return nil }
        thread = nil
        return ticket("clear")
    }

    static func eligible(_ plan: RequestPlan, temporary: Bool, remote: Bool, spoken: Bool) -> Bool {
        !temporary && !remote && !spoken && plan.current.mode == .local
            && plan.current.attachments.isEmpty && plan.temporary.isEmpty
            && !plan.localEvidence && !plan.observePolicy && plan.studioSeed == nil && plan.studioProfile == nil
            && plan.turns.allSatisfy { $0.attachments.isEmpty && $0.mode == .local }
    }
}

extension Engine {
    func prefixTicket(for thread: UUID, plan: RequestPlan, temporary: Bool, remote: Bool, spoken: Bool) -> String? {
        guard prefix != nil else { return nil }
        guard online, owns, !proofSession, profile.nativeTextOnly,
              UserDefaults.standard.bool(forKey: MLXPrefix.preference),
              MLXPrefix.eligible(plan, temporary: temporary, remote: remote, spoken: spoken)
        else { clearPrefix(); return nil }
        return prefix?.use(thread)
    }

    func clearPrefix() {
        guard let ticket = prefix?.revoke() else { return }
        // Retire the local scope synchronously. A delayed clear can never
        // invalidate a newer scope. The provider also expires idle entries.
        Task {
            var request = URLRequest(url: Loopback.engine.appending(path: "prefix/clear"), timeoutInterval: 2)
            request.httpMethod = "POST"
            request.setValue(ticket, forHTTPHeaderField: "X-Tensor-Prefix")
            _ = try? await Loopback.session.data(for: request)
        }
    }
}
