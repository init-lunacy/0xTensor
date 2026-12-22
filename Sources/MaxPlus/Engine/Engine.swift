import AppKit
import Foundation
import OSLog
import Observation

struct EngineStats: Decodable, Sendable {
    struct Weights: Decodable {
        var released: Bool
        var restoring: Bool
        var idle_release_seconds: Int?
    }
    struct Memory: Decodable {
        var current_bytes: Double
        var peak_bytes: Double
    }
    struct Metrics: Decodable {
        var decode_output_tokens: Int?
        var decode_tokens_per_second: Double?
        var draft_acceptance_rate: Double?
        var drafted_tokens, accepted_draft_tokens: Int?
        var prefill_wall_ms, decode_wall_ms: Double?
    }
    struct ActiveRequest: Decodable, Sendable {}
    struct Governor: Decodable, Sendable {
        let limit_bytes: UInt64?
        var host_headroom_bytes: UInt64?
    }
    struct Identity: Decodable, Sendable {
        struct KV: Decodable, Sendable { let format: String?; var target_model_sha256: String? }
        struct Cache: Decodable, Sendable {
            let activations: String?
            var build_id, cached_states, loaded_model_layout_sha256: String?
        }
        let kv: KV?
        let cache: Cache?
    }
    var provider_settings: ProviderSettings?
    var instance: Instance?
    var gpu_share: GPU?
    var verify_rows: String?
    var disk: Disk?
    var requests: Requests?
    var cache: Reuse?
    var scheduler: Scheduler?
    var memory_governor: Governor?
    var identity: Identity?
    var active_requests: [ActiveRequest]?
    var weights: Weights
    var memory_actual: Memory
    var maximum_context_tokens: Int
    var memory_pressure: String
    var thermal_state: String
    var metrics: Metrics
    static func read() async throws -> Self {
        try JSONDecoder().decode(
            Self.self, from: await Loopback.get(Loopback.engine.appending(path: "status")))
    }
}

@MainActor @Observable final class Engine {
    enum Phase: Equatable {
        case stopped, checking, loading, online
        case failed(String)
    }
    private(set) var root: URL
    private(set) var standalone =
        Bundle.main.object(forInfoDictionaryKey: "MaxPlusPortable") as? Bool == true
    private(set) var profile = Profile()
    private(set) var phase = Phase.stopped
    private(set) var stats: EngineStats?
    private(set) var owns = false
    private(set) var proofSession = false
    private(set) var started = Date()
    private(set) var activity: [String] = []
    @ObservationIgnored var prefix: MLXPrefix?
    @ObservationIgnored private var admission: RouterAdmission?
    private(set) var verifying = false
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "local.heretic.MaxPlus", category: "Engine")
    init() {
        let path = Bundle.main.object(forInfoDictionaryKey: "MaxPlusDirectory") as? String ?? ""
        root = URL(filePath: path).resolvingSymlinksInPath()
    }
    /// Never persist or execute a folder supplied by a document or an agent.
    func connectInstallation(_ folder: URL, selected: Profile?, candidate: Bool = false) async throws {
        guard standalone else { return }
        let path = folder.resolvingSymlinksInPath()
        try await Task.detached {
            try RuntimeIntegrity.verify(path, stock: true)
            // Explicit switches already hashed the import in ModelCatalog.
            try selected?.verifyModel(at: path, thorough: !candidate)
        }.value
        try Task.checkCancellation()
        root = path
        if let selected { profile = selected }
        if !candidate { standalone = false }
    }

    /// Idle weights are released after ten minutes and take seconds to return. A call starts
    /// that at once, and has the engine read its instructions while the person is still speaking.
    func wake() -> Task<Void, Never>? {
        guard online else { return nil }
        let folder = root, runtime = profile.runtime
        return Task.detached(priority: .userInitiated) {
            var plan = RequestPlan(turns: [], current: Turn(question: "Say OK.", mode: .local, effort: .none))
            plan.runtime = runtime
            plan.guide = SpokenStyle.guide
            _ = try? await ChatClient.generate(plan, vault: Vault(), root: folder, purpose: .benchmark)
        }
    }

    var online: Bool { phase == .online }
    var loading: Bool { phase == .loading || phase == .checking }
    var label: String { status.state.label }
    private func record(_ text: String) {
        log.notice("\(text,privacy:.public)")
        activity.insert(Date().formatted(date: .omitted, time: .standard) + "    " + text, at: 0)
        activity = Array(activity.prefix(20))
    }
    func start(_ requested: Profile, requireVacant: Bool = false, proof: Bool = false, candidate: Bool = false) {
        guard (!standalone || candidate), !loading, !online else { return }
        verifying = candidate
        monitor?.cancel()
        proofSession = proof
        profile = requested
        started = Date()
        phase = .checking
        let path = root
        monitor = Task { [weak self] in
            guard let self else { return }
            do {
                let active = try await Task.detached {
                    try RuntimeIntegrity.verify(
                        path, stock: requested.runtime == .stock,
                        studio: requested.deployment != nil)
                    try requested.verifyModel(at: path)
                    return try Listener.hasListener()
                }.value
                try Task.checkCancellation()
                if active && (requireVacant || requested != Profile()) { throw Listener.conflict }
                if !active {
                    started = Date()
                    try launch(candidate: candidate)
                    phase = .loading
                }
                var misses = 0
                while !Task.isCancelled {
                    if let process, !process.isRunning {
                        throw AppFailure(
                            "The local engine exited. Check available memory and try again.")
                    }
                    do {
                        if !online {
                            try await Task.detached {
                                try Listener.verify(at: path, runtime: requested.runtime)
                            }.value
                            try await Listener.confirm(candidate: candidate)
                        }
                        let fresh = try await EngineStats.read()
                        try Task.checkCancellation()
                        if !online {
                            record(owns ? "Local engine started" : "Connected to existing local engine")
                        }
                        if let stats, stats.weights.released != fresh.weights.released {
                            record(fresh.weights.released ? "Weights released" : "Weights restored")
                        }
                        stats = fresh
                        phase = .online
                        misses = 0
                    } catch {
                        try Task.checkCancellation()
                        misses += 1
                        if online && misses >= 2 {
                            throw AppFailure(
                                "The connection to the local engine was lost. Reconnect to continue.")
                        }
                        if !online && ((active && misses > 6) || Date().timeIntervalSince(started) > 170)
                        {
                            throw AppFailure(
                                active
                                    ? "Cannot verify the running server. Close other builds using ports 8863 and 8864, then retry."
                                    : "Loading timed out. Close memory-heavy apps or other local models and try again."
                            )
                        }
                    }
                    try await Task.sleep(for: online ? .seconds(5) : .seconds(1))
                }
            } catch {
                guard !Task.isCancelled else { return }
                terminateOwned()
                phase = .failed(error.localizedDescription)
                record("Connection failed")
            }
        }
    }
    private func launch(candidate: Bool) throws {
        try RuntimeIntegrity.verifyRouter()
        let gate = try RouterAdmission()
        if !candidate { try gate.open() }
        admission = gate
        guard let guardian = Bundle.main.url(forResource: "Guardian", withExtension: "zsh") else {
            throw AppFailure("Missing launcher helper. Reinstall 0xTensor.")
        }
        let task = Process()
        task.executableURL = URL(filePath: "/bin/zsh")
        task.currentDirectoryURL = root
        task.arguments = ["-f", guardian.path] + (try profile.guardianArguments(at: root, proof: proofSession))
        task.environment = profile.launchEnvironment(home: NSHomeDirectory())
        prefix = profile.nativeTextOnly && !proofSession ? MLXPrefix() : nil
        task.environment?["TENSOR_ADMISSION"] = admission?.path
        task.environment?["TENSOR_MLX_PREFIX_KEY"] = prefix?.launchKey
        if proofSession { task.environment?["TENSOR_PROOF_COLD_PREFIX"] = "1" }
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
        owns = true
        process = task
        record("Starting headless service")
    }
    private func terminateOwned() {
        if let process, process.isRunning { process.terminate() }
        process = nil
        admission = nil
        verifying = false
        prefix = nil
        owns = false
        stats = nil
    }
    func stop() {
        monitor?.cancel()
        monitor = nil
        record(owns ? "Stopping owned service" : "Disconnected")
        terminateOwned()
        phase = .stopped
    }
    /// Only stop an app-managed, idle service. New launches must win both ports.
    func drain(requireAdmission: Bool = false) async throws {
        guard !loading else { throw AppFailure("Wait for startup before switching.") }
        if online {
            guard owns else {
                throw AppFailure("The web launcher owns this engine. Stop it before switching.")
            }
            guard !requireAdmission || admission != nil else {
                throw AppFailure("This service cannot switch safely while running. Stop it and update the runtime first.")
            }
            let owner = process
            let state = try await EngineStats.read()
            guard owns, online, owner === process else { throw Listener.conflict }
            guard state.active_requests?.isEmpty == true else {
                throw AppFailure("The engine is in use. Finish the current reply first.")
            }
        }
        try admission?.close()
        let old = process
        stop()
        try await Listener.waitForShutdown(of: old)
    }
    func activate(_ next: Profile, proof: Bool = false, candidate: Bool = false) async throws {
        if !candidate && !verifying && !proof && !proofSession && online && next == profile { return }
        try RuntimeIntegrity.verifyRouter()
        try await drain(requireAdmission: candidate)
        try Task.checkCancellation()
        start(next, requireVacant: true, proof: proof, candidate: candidate)
        while loading { try await Task.sleep(for: .milliseconds(150)) }
        if case .failed(let reason) = phase { throw AppFailure(reason) }
        guard online, profile == next, owns else { throw AppFailure("Could not confirm this model.") }
    }
    func rejectCandidate() async throws {
        guard verifying else { return }
        let old = process
        stop()
        try await Listener.waitForShutdown(of: old)
    }

    func confirmCandidate(_ expected: Profile) throws {
        guard verifying, online, owns, profile == expected, process?.isRunning == true,
            admission != nil else { throw Listener.conflict }
        try Listener.verify(at: root, runtime: expected.runtime)
    }

    /// The durable selection has already committed. A failed reopen must
    /// reconnect to that choice rather than rolling back a successful commit.
    func publishCandidate(_ expected: Profile) throws {
        do {
            try confirmCandidate(expected)
            try admission?.open()
            standalone = false
            verifying = false
        } catch {
            stop()
            throw AppFailure("The model was saved. Reconnect to finish opening it.")
        }
    }

    func openWeb() {
        guard online, !verifying else { return }
        NSWorkspace.shared.open(Loopback.web)
    }
}
#if DEBUG
    extension Engine {
        func previewReady() { phase = .online; stats = .preview(.ready) }
    }
#endif


#if DEBUG
extension EngineStats {
    static func preview(_ state:EngineStatus.State) -> Self {
            EngineStats(
                memory_governor: .init(limit_bytes: 22 << 30),
                weights: .init(
                    released: state == .idle, restoring: state == .restoring, idle_release_seconds: 600),
                memory_actual: .init(
                    current_bytes: state == .idle ? 0 : 15.5 * 1_073_741_824,
                    peak_bytes: 18 * 1_073_741_824),
                maximum_context_tokens: 65536, memory_pressure: "normal", thermal_state: "nominal",
                metrics: .init(decode_tokens_per_second: 42))
    }
}
#endif
