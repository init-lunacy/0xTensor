import CryptoKit
import Foundation

/// A bounded observation on the active service. No conversation history, priors or winners.
struct MacDiagnostic: Sendable {
    let trial: Trial
    let samples: [Sample]
    let pressure: String
    let footprint: Double
    struct Sample: Sendable {
        let name: String
        let elapsed: Double
        let first: Double?
        let cached: Int?
        let input: Int?
        let calls: Int?
    }
    var advice: String {
        if ["warning","critical"].contains(pressure.lowercased()) {
            return "Memory pressure is elevated. Wait before comparing profiles."
        }
        if let follow = samples.first(where: { $0.name == "Follow-up" }), let cached = follow.cached {
            if cached > 0 { return "The engine reused \(cached) tokens on the follow-up. Check generation time next." }
            return "No cached tokens reported on the follow-up. Check input processing."
        }
        return "Prefix reuse is unreported. Compare observed reply times directly."
    }

    static func request(_ text: String, trial: Trial, root: URL, turns: [Turn] = []) async throws -> Turn {
        let vault = Vault(folder: .temporaryDirectory, key: SymmetricKey(size: .bits256))
        var plan = RequestPlan(turns: turns, current: Turn(question: text, mode: .local, effort: trial.effort))
        plan.runtime = trial.profile.runtime
        plan.observePolicy = trial.profile.deployment != nil
        return try await ChatClient.generate(plan, vault: vault, root: root)
    }
}

extension StudioController {
    func diagnose(_ store: Workspace, chart: Bool = false) {
        let lab = store.lab
        lab.perform(store, restore: true) {
            let engine = store.engine
            let trial = Trial(profile: engine.profile, effort: store.effort)
            @MainActor func ready() async throws -> EngineStats {
                try Task.checkCancellation()
                guard !store.locked, engine.online, engine.owns, !engine.proofSession, engine.profile == trial.profile,
                    ["fair","nominal"].contains(StudioHardware.thermal) else {
                    throw AppFailure("Use an idle, app-managed engine at a stable temperature.")
                }
                let status = try await EngineStats.read()
                if ["critical", "warning"].contains(StudioHardware.hostPressure) {
                    throw AppFailure("Wait for memory pressure to ease before checking this model.")
                }
                guard status.active_requests?.isEmpty == true, status.memory_pressure.lowercased() != "critical" else {
                    throw AppFailure("Wait for the engine and memory to become available.")
                }
                return status
            }
            _ = try await ready()
            if chart {
                self.assistantResult = nil
                lab.updateStatus("Checking a chart and a follow-up correction…")
                let result = try await AssistantCheck.evaluate(profile: trial.profile, runtime: trial.profile.runtime,
                                                               root: engine.root, effort: trial.effort)
                _ = try await ready()
                self.assistantResult = (trial, result)
                lab.updateStatus(result.passed ? "Both chart checks passed" : "Review chart values")
                return
            }
            self.diagnostic = nil
            lab.updateStatus("Warming the current model…")
            _ = try await MacDiagnostic.request("Reply only with OK.", trial: trial, root: engine.root)
            var samples = [MacDiagnostic.Sample]()
            @MainActor func measure(_ name: String, _ question: String, turns: [Turn] = []) async throws -> Turn {
                _ = try await ready()
                lab.updateStatus("Checking " + name.lowercased() + "…")
                let start = ProcessInfo.processInfo.systemUptime
                let answer = try await MacDiagnostic.request(question, trial: trial, root: engine.root, turns: turns)
                samples.append(.init(name: name, elapsed: ProcessInfo.processInfo.systemUptime - start,
                                     first: answer.firstText, cached: answer.studioTrace?.cached,
                                     input: answer.studioTrace?.input, calls: answer.studioTrace?.calls))
                return answer
            }
            let item = "The launch labels in order are amber, birch, coral and dune. Reply with only the second label."
            let first = try await measure("Warm reply", item)
            _ = try await measure("Follow-up", "Now give only the third label.", turns: [first])
            _ = try await measure("Changed prefix", "The market stalls are oak, elm, ivy and fern. Reply with only the second name.")
            if !trial.profile.nativeTextOnly {
                _ = try await measure("Local computation", "Calculate 4741 multiplied by 3187. Return just the integer.")
            }
            let status = try await ready()
            self.diagnostic = MacDiagnostic(trial: trial, samples: samples, pressure: status.memory_pressure == "unreported" ? StudioHardware.hostPressure : status.memory_pressure,
                                            footprint: status.memory_actual.current_bytes / 1_073_741_824)
            lab.updateStatus("Local check complete")
        }
    }
}
