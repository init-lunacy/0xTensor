import CryptoKit
import Foundation

extension OptimizationLab {
    /// The classic paths only consume samples. Autopilot also needs phase costs
    /// from the exact same invocation, including resident-engine reuse.
    func evaluate(
        _ trial: Trial, probes: [Probe], passes: Int, engine: Engine, stage: String, done: inout Int,
        total: Int, pilotLimit: Duration? = nil
    ) async throws -> TrialResult {
        try await measureTrial(
            trial, probes: probes, passes: passes, engine: engine,
            stage: stage, done: &done, total: total, pilotLimit: pilotLimit, measurePhases: false
        ).result
    }

    func measureTrial(
        _ trial: Trial, probes: [Probe], passes: Int, engine: Engine, stage: String, done: inout Int,
        total: Int, pilotLimit: Duration? = nil, measurePhases: Bool, buildSeconds: Double = 0,
        comparisonBlock: Int? = nil, proof: Bool = false, limitGiB: Int = 22
    ) async throws -> (result: TrialResult, preparation: ExecutionCost?) {
        let vault = Vault(folder: .temporaryDirectory, key: SymmetricKey(size: .bits256))
        try Task.checkCancellation()
        live.start(trial.id, questions: probes.count * passes)
        let activeStage = stage + (trial.profile.deployment.map { " · " + $0.backend.label } ?? "")
        updateStatus(activeStage + " · Preparing " + trial.label)
        var preparation: ExecutionCost?
        let startLoad = ProcessInfo.processInfo.systemUptime
        let reused =
            !proof && measurePhases && trial.profile.deployment != nil && engine.owns && engine.online
            && engine.profile.resident == trial.profile.resident
        if !reused { try await engine.activate(trial.profile, proof: proof) }
        let loaded = ProcessInfo.processInfo.systemUptime
        let root = engine.root
        @Sendable func ask(_ text: String, purpose: ChatClient.Purpose = .benchmark, order: Int = 0)
            async throws -> Turn
        {
            var request = RequestPlan(
                turns: [], current: Turn(question: text, mode: .local, effort: trial.effort))
            request.runtime = trial.profile.runtime
            request.observePolicy = proof
            if !proof && trial.profile.deployment != nil {
                request.studioSeed =
                    271828 + UInt32(order) + UInt32(comparisonBlock.map { 2 + $0 / 2 } ?? 0)
                if measurePhases { request.studioProfile = trial.profile }
            }
            return try await ChatClient.generate(request, vault: vault, root: root, purpose: purpose)
        }
        // Health checks belong outside the reply clock and the pilot deadline.
        func checkReady() async throws -> EngineStats? {
            guard proof else { return nil }
            let stats = try await EngineStats.read()
            guard stats.active_requests?.isEmpty == true else {
                throw AppFailure("The engine is busy. Resume after the current request.")
            }
            try StudioHardware.requireHeadroom(stats, limitGiB: limitGiB)
            return stats
        }
        _ = try await checkReady()
        let warm = try await ask("Respond only with OK.", purpose: .chat)
        if measurePhases {
            if trial.profile.deployment != nil {
                try EvidenceChecks.verify(warm.studioTrace, for: trial)
            }
            preparation = ExecutionCost(
                build: buildSeconds, activation: loaded - startLoad,
                warmup: ProcessInfo.processInfo.systemUptime - loaded, reused: reused)
        }
        if proof { try StudioHardware.requireHeadroom(try await EngineStats.read(), limitGiB: limitGiB) }
        var row = TrialResult(trial: trial)
        for pass in 0..<passes {
            for index in probes.indices {
                try Task.checkCancellation()
                let probe = probes[ProbeOrder.index(index, pass: pass, count: probes.count)]
                updateStatus("\(activeStage) · \(trial.label) · \(done + 1) of \(total)")
                let before = try await checkReady()
                let start = ProcessInfo.processInfo.systemUptime
                let response: Turn?
                if let pilotLimit {
                    response = try await PilotDeadline.run(limit: pilotLimit) {
                        try await ask(probe.q, order: pass)
                    }
                } else {
                    response = try await ask(probe.q, order: pass)
                }
                try Task.checkCancellation()
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                row.samples.append(
                    try await sample(
                        response, trial: trial, probe: probe, pass: pass, elapsed: elapsed,
                        measurePhases: measurePhases, proof: proof, limitGiB: limitGiB, before: before))
                if let result = row.samples.last { live.accept(result.correct) }
                done += 1
                try Task.checkCancellation()
                updateProgress(completed: done, total: total)
            }
        }
        return (row, preparation)
    }

    private func sample(
        _ response: Turn?, trial: Trial, probe: Probe, pass: Int, elapsed: Double, measurePhases: Bool, proof: Bool, limitGiB: Int, before: EngineStats?
    ) async throws -> TrialSample {
        var stats = try await EngineStats.read()
        if response == nil {
            // A cancelled generation can take a moment to leave the server.
            for _ in 0..<50 where stats.active_requests?.isEmpty != true {
                try await Task.sleep(for: .milliseconds(100))
                stats = try await EngineStats.read()
            }
            guard stats.active_requests?.isEmpty == true else {
                throw AppFailure(
                    "The timed-out pilot did not release the engine. Resume screening.")
            }
        }
        if proof { try StudioHardware.requireHeadroom(stats, limitGiB: limitGiB) }
        if proof && stats.effectiveProvider?.matches(trial, proof: true) != true {
            throw AppFailure("Cannot confirm the effective provider setting. Comparison stopped.")
        }
        if proof && trial.profile.deployment == nil && response == nil {
            throw AppFailure("The Splash screen timed out. Incomplete tool and draft counters cannot be compared. Resume when idle.")
        }
        let answer = response ?? Turn(question: probe.q, mode: .local, effort: trial.effort)
        guard StudioHardware.thermal != "critical",
            stats.memory_pressure.lowercased() != "critical",
            stats.thermal_state.lowercased() != "critical"
        else { throw AppFailure("Run halted under critical memory or thermal pressure.") }
        if measurePhases && trial.profile.deployment != nil && response != nil {
            try EvidenceChecks.verify(answer.studioTrace, for: trial)
        }
        let splash = try trial.profile.deployment == nil
            ? before.map { try stats.splashDelta(from: $0, trial: trial, actions: answer.actions) } : nil
        let timing =
            answer.firstText.map { elapsed - (answer.seconds ?? elapsed) + $0 } ?? elapsed
        return TrialSample(
            prompt: probe.id, pass: pass, correct: response != nil && probe.accepts(answer),
            seconds: elapsed, firstText: timing,
            peakGiB: stats.memory_actual.peak_bytes / 1_073_741_824,
            decodeRate: answer.speed, thermal: proof && stats.thermal_state.lowercased() == "unreported"
                ? StudioHardware.thermal : stats.thermal_state,
            emptyAnswer: answer.answer.isEmpty ? true : nil,
            draftAcceptance: measurePhases
                ? splash?.acceptance
                : stats.metrics.draft_acceptance_rate.flatMap {
                    (0...1).contains($0) ? $0 : nil
                }, completionTokens: answer.tokens,
            toolRetries: answer.actions.filter { $0.hasPrefix("Calculation unavailable") }
                .count,
            outputLimit: answer.actions.contains { $0.hasPrefix("Output limit") },
            deadline: response == nil ? true : nil,
            trace: measurePhases ? answer.studioTrace : nil,
            visibleSeconds: proof && answer.firstText != nil ? timing : nil, splash: splash)
    }
}
