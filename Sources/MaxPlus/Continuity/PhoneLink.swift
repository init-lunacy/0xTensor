import CryptoKit
import Foundation
import Network
import Security

/// The only credential shared across devices. Never derived from a vault key.
struct PhoneGrant: Codable, Equatable, Sendable {
    static let service = "_0xtensor._tcp"
    let id: UUID
    let secret: Data
    private var hint: String?
    var route: LocalRoute? { hint.flatMap(LocalRoute.init) }

    func routed(to port: NWEndpoint.Port) -> Self {
        var copy = self
        copy.hint = LocalRoute.current(port: port)?.encoded
        return copy
    }

    init() {
        id = UUID()
        secret = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    var name: String { "Tensor-" + id.uuidString }
    var invitation: String {
        "0xTensor/1/" + id.uuidString + "/" + secret.base64EncodedString() + (hint.map { "|" + $0 } ?? "")
    }

    init?(invitation: String) {
        guard invitation.utf8.count <= 114 else { return nil }
        let fields = invitation.split(separator: "|", omittingEmptySubsequences: false)
        guard let token = fields.first, fields.count <= 2, token.utf8.count == 92,
              token.hasPrefix("0xTensor/1/"),
              let id = UUID(uuidString: String(token.dropFirst(11).prefix(36))),
              let secret = Data(base64Encoded: String(token.suffix(44))), secret.count == 32
        else { return nil }
        if fields.count == 2 {
            guard let route = LocalRoute(String(fields[1])) else { return nil }
            hint = route.encoded
        }
        self.id = id
        self.secret = secret
        guard self.invitation == invitation else { return nil }
    }

    func parameters() -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        let suite = tls_ciphersuite_t(rawValue: TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256)!
        sec_protocol_options_append_tls_ciphersuite(options, suite)
        sec_protocol_options_set_tls_resumption_enabled(options, false)
        sec_protocol_options_add_pre_shared_key(
            options, secret.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData,
            Data(name.utf8).withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData)
        // A certificate, even a trusted one, cannot replace possession of the device key.
        sec_protocol_options_set_verify_block(options, { _, _, complete in complete(false) }, .global())
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 8
        return NWParameters(tls: tls, tcp: tcp)
    }
}

struct PhoneIndex: Codable, Identifiable, Sendable, Equatable {
    let id: UUID
    let title: String
    let updated: Date
    var pinned: Bool? = nil
    var preview: String? = nil
}

struct PhoneTurn: Codable, Identifiable, Sendable {
    let id: UUID
    let question: String
    var answer, state: String
    var work: String? = nil
    var speed: Double? = nil
    var hasFiles: Bool? = nil
}

struct PhoneModel: Codable, Sendable, Equatable, Identifiable {
    let id: String
    let name: String
}

struct PhoneSpeechRoute: Codable, Equatable, Sendable {
    let id: String
    let name: String
    let localAPI: Bool
}

/// The Mac resolves every identifier against its own inventory. No paths,
/// executable arguments, settings writes or model URLs cross the wire.
struct PhoneControls: Codable, Sendable, Equatable {
    let current: PhoneModel?
    let models: [PhoneModel]
    let canSend, canSwitch, effort, cards, dictation, handoff: Bool
    let switching: Bool
    let problem: String?
    var speech: PhoneSpeechRoute? = nil
    var liveVoice: Bool? = nil
    var receipts: Bool? = nil
    var draftHandoff: Bool? = nil
    var microphone: UUID? = nil
    var camera: Bool? = nil
    var documents: Bool? = nil
    var assistance: Bool? = nil
    var nanoPlacement: String? = nil
    var macWarning: Bool? = nil
}

struct PhoneOptions: Codable, Sendable {
    let effort: String
    let cards: Bool
    var model: String? = nil
    var dictated: Bool? = nil
}

struct PhoneTransfer: Codable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable { case draft, microphone, camera, document }
    var id = UUID()
    let kind: Kind
    let thread: UUID?
    let text: String
    var ticket: UUID? = nil
    var jpeg: Data? = nil
    var dictated = false
}

enum PhoneRequest: Codable, Sendable {
    case transfer(PhoneTransfer)
    case pair
    case list
    case listWithPreviews
    case read(UUID)
    case follow(thread: UUID, last: UUID, bytes: Int, state: String)
    case send(thread: UUID?, after: UUID?, id: UUID, text: String, options: PhoneOptions? = nil)
    case receipt(UUID)
    case offer(UUID)
    case controls
    case selectModel(String)
    case live(LiveRequest)
    case transcribe(id: UUID, route: String, bytes: Int)
    case stop(thread: UUID, id: UUID)
}

enum PhoneResponse: Codable, Sendable {
    case paired(PhoneGrant)
    case index([PhoneIndex], active: UUID?, revision: Int? = nil, controls: PhoneControls? = nil)
    case receipt(UUID, thread: UUID?)
    case offered
    case controls(PhoneControls)
    case live(LivePacket)
    case audioReady(UUID)
    case transcript(UUID, String)
    case thread(UUID, [PhoneTurn], busy: Bool, controls: PhoneControls? = nil)
    case suffix(String, state: String, busy: Bool, work: String? = nil, speed: Double? = nil, controls: PhoneControls? = nil)
    case issue(String)
}

/// Each peer has one read outstanding. A malformed or oversized frame ends the session.
@MainActor final class PhoneLink {
    let connection: NWConnection
    var closed: (() -> Void)?
    private(set) var networkError: NWError?
    private(set) var localNetworkDenied = false
    private(set) var established = false
    private var stopped = false
    private var timeout: Task<Void, Never>?

    init(_ connection: NWConnection) { self.connection = connection }

    /// Both screens derive their comparison code from this exact TLS handshake.
    var confirmation: String? {
        let label = "EXPORTER-0xTensor-Verify-1"
        guard let tls = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata,
              let bytes = sec_protocol_metadata_create_secret(
                tls.securityProtocolMetadata, label.utf8.count, label, 4) else { return nil }
        let code = (bytes as DispatchData).reduce(UInt64.zero) { $0 * 256 + UInt64($1) }
        return String(format: "%06d", Int(code % 1_000_000))
    }

    func start(seconds: Int = 12, ready: @escaping @MainActor () -> Void) {
        deadline(seconds)
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { [weak self] in
                guard let self, !stopped else { return }
                switch state {
                case .ready:
                    guard let tls = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata,
                          sec_protocol_metadata_get_negotiated_tls_ciphersuite(tls.securityProtocolMetadata).rawValue
                            == TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256
                    else { close(); return }
                    guard !established else { return }
                    established = true
                    networkError = nil
                    localNetworkDenied = false
                    timeout?.cancel()
                    ready()
                case .waiting(let error):
                    // Network.framework can resume after the local-network prompt.
                    // Keep the original deadline. Never replay an established send.
                    networkError = error
                    localNetworkDenied = connection.currentPath?.unsatisfiedReason == .localNetworkDenied
                    if case .tls = error { close(); return }
                    if established { close() }
                case .failed(let error):
                    networkError = error
                    localNetworkDenied = connection.currentPath?.unsatisfiedReason == .localNetworkDenied
                    close()
                case .cancelled: close()
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    func close() {
        guard !stopped else { return }
        stopped = true
        timeout?.cancel()
        connection.cancel()
        let action = closed
        closed = nil
        action?()
    }

    private func deadline(_ seconds: Int) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.close()
        }
    }

    func send<T: Encodable>(_ value: T, then: @escaping @MainActor () -> Void) {
        guard !stopped, let data = try? JSONEncoder().encode(value), data.count <= 4 << 20 else {
            close()
            return
        }
        writeFrame(data, then: then)
    }

    /// Audio is accepted only after the paired Mac validates the route and size.
    func sendAudio(_ data: Data, then: @escaping @MainActor () -> Void) {
        guard !stopped, data.isEmpty || SpeechPCM.permits(data.count) else { close(); return }
        writeFrame(data, then: then)
    }

    func readAudio(expected: Int, then: @escaping @MainActor (Data) -> Void) {
        guard SpeechPCM.permits(expected) else { close(); return }
        deadline(15)
        receive(4) { [weak self] header in
            guard let self else { return }
            let count = header.reduce(0) { $0 * 256 + Int($1) }
            if count == 0 { timeout?.cancel(); then(Data()); return }
            guard count == expected else { close(); return }
            receive(count) { [weak self] data in
                self?.timeout?.cancel()
                then(data)
            }
        }
    }

    private func writeFrame(_ data: Data, then: @escaping @MainActor () -> Void) {
        deadline(12)
        var count = UInt32(data.count).bigEndian
        let frame = withUnsafeBytes(of: &count) { Data($0) } + data
        connection.send(content: frame, completion: .contentProcessed { [weak self] error in
            MainActor.assumeIsolated { [weak self] in
                guard let self, !stopped else { return }
                if error != nil { close() } else { timeout?.cancel(); then() }
            }
        })
    }

    func read<T: Decodable>(_ type: T.Type, limit: Int, seconds: Int = 15,
                            then: @escaping @MainActor (T) -> Void) {
        deadline(seconds)
        receive(4) { [weak self] header in
            guard let self else { return }
            let count = header.reduce(0) { ($0 << 8) | Int($1) }
            guard count > 0, count <= limit else { close(); return }
            receive(count) { [weak self] bytes in
                guard let self, let value = try? JSONDecoder().decode(type, from: bytes) else {
                    self?.close()
                    return
                }
                timeout?.cancel()
                then(value)
            }
        }
    }

    private func receive(_ count: Int, then: @escaping @MainActor (Data) -> Void) {
        connection.receive(minimumIncompleteLength: count, maximumLength: count) {
            [weak self] data, _, _, error in
            MainActor.assumeIsolated { [weak self] in
                guard let self, !stopped else { return }
                guard error == nil, let data, data.count == count else { close(); return }
                then(data)
            }
        }
    }
}
