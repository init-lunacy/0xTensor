import Foundation

/// A snapshot of the selected profile and readings from its own running service.
/// Configuration limits are useful in the editor but never stand in for a live measurement.
struct EngineStatus {
    enum State: Equatable, CaseIterable, Sendable {
        var busy: Bool { self == .loading || self == .connecting || self == .restoring }
        case stopped, connecting, loading, ready, idle, restoring, failed
        var label: String {
            switch self {
            case .stopped: "Stopped"
            case .connecting: "Connecting"
            case .loading: "Loading model"
            case .ready: "Ready"
            case .idle: "Idle · Weights released"
            case .restoring: "Waking up"
            case .failed: "Needs attention"
            }
        }
        var symbol: String {
            switch self {
            case .stopped: "stop.circle"
            case .loading, .connecting, .restoring: "circle.dotted"
            case .ready: "sparkles"
            case .idle: "moon.stars"
            case .failed: "exclamationmark.circle"
            }
        }
    }

    let profile: Profile
    let state: State
    let stats: EngineStats?
    let owns: Bool
    let model: String

    init(
        profile: Profile, phase: Engine.Phase, stats: EngineStats?, owns: Bool,
        receipts: [ModelReceipt] = []
    ) {
        self.profile = profile
        self.owns = owns
        self.stats = phase == .online ? stats : nil
        let importedName = profile.deployment?.source.asset.flatMap { asset in
            receipts.first(where: { $0.id == asset.id })?.package.model.id
        }
        model = profile.displayLabel(importedName: importedName)
        switch phase {
        case .online:
            if stats?.weights.restoring == true {
                state = .restoring
            } else if stats?.weights.released == true {
                state = .idle
            } else {
                state = .ready
            }
        case .checking: state = .connecting
        case .loading: state = .loading
        case .failed: state = .failed
        case .stopped: state = .stopped
        }
    }

    var provider: String { profile.serviceLabel }
    var connection: String {
        if owns && state != .stopped && state != .failed { return "Managed by this app" }
        switch state {
        case .ready, .idle, .restoring: return "Existing web server"
        default: return "Not connected"
        }
    }
    var context: String? {
        guard let n = stats?.maximum_context_tokens, n > 0 else { return nil }
        return "\(n.formatted()) tokens"
    }
    var memory: String? { stats.flatMap { Self.gib($0.memory_actual.current_bytes) } }
    var peak: String? { stats.flatMap { Self.gib($0.memory_actual.peak_bytes) } }
    var budget: String? {
        guard let n = stats?.memory_governor?.limit_bytes, n > 0 else { return nil }
        return Self.gib(Double(n))
    }
    var decode: String? {
        guard let speed = stats?.metrics.decode_tokens_per_second, speed.isFinite, speed > 0 else {
            return nil
        }
        return String(format: "%.1f tok/s", speed)
    }
    var cache: String? {
        guard profile.allowsMedia, let identity = stats?.identity,
            let format = identity.kv?.format, !format.isEmpty
        else { return nil }
        var text = format.uppercased() + " KV"
        if let state = identity.cache?.activations, !state.isEmpty {
            text += " · " + state.uppercased() + " state"
        }
        return text
    }
    var releasePolicy: String? {
        guard let seconds = stats?.weights.idle_release_seconds, seconds > 0 else { return nil }
        let duration = Duration.seconds(seconds).formatted(
            .units(allowed: [.hours, .minutes, .seconds]))
        return "Idle weights release after \(duration) and reload on the next message."
    }
    private static func gib(_ bytes: Double) -> String? {
        guard bytes.isFinite, bytes >= 0 else { return nil }
        return String(format: "%.2f GiB", bytes / 1_073_741_824)
    }
}

extension Engine {
    var status: EngineStatus { EngineStatus(profile: profile, phase: verifying ? .checking : phase, stats: stats, owns: owns) }
}

extension Workspace {
    var engineStatus: EngineStatus {
        EngineStatus(
            profile: catalog.previousProfile ?? engine.profile, phase: engine.verifying ? .checking : engine.phase, stats: engine.stats,
            owns: engine.owns, receipts: catalog.receipts)
    }
}

extension Engine {
    var diagnostics: String {
        let snapshot = status
        var lines = [
            "0xTensor "
                + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                    ?? "") + " • macOS " + ProcessInfo.processInfo.operatingSystemVersionString,
            "Profile: " + profile.key, "Engine: " + label,
            "Launch: " + (owns ? "managed" : "external or stopped"),
        ]
        if let stats = snapshot.stats {
            lines.append("Thermal: \(stats.thermal_state) • Memory pressure: \(stats.memory_pressure)")
            if let context = snapshot.context { lines.append("Context: " + context) }
            if let memory = snapshot.memory { lines.append("Memory: " + memory) }
            if let peak = snapshot.peak { lines.append("Peak: " + peak) }
            if let limit = snapshot.budget { lines.append("Budget: " + limit) }
            if let speed = snapshot.decode { lines.append("Decode rate: " + speed) }
        }
        return (lines + activity).joined(separator: "\n")
    }
}
