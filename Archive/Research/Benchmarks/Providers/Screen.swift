// Isolated hardware screen only; never applies a profile. See README.md.
import Foundation
import CryptoKit
@testable import MaxPlus

@main struct Screen {
    static func main() async {
        do { try await block() }
        catch { print("Fixture failed", error); exit(1) }
    }
    static func block() async throws {
        let args = CommandLine.arguments
        let folder = URL(filePath: args[1]).resolvingSymlinksInPath()
        let path = folder.appending(path: "partial.json")
        if args.count == 3, args[2] == "--seal" {
            let run = try JSONDecoder().decode(Campaign.self, from: Data(contentsOf: path))
            guard !run.finished, run.plan.intent?.isSplash == true, try run.next() == nil else {
                throw AppFailure("Only terminal Splash measurements can be recovered.")
            }
            try await seal(run, in: folder, diagnostic: true)
            return
        }
        let api = URL(string: "http://127.0.0.1:\(args[2])/status")!
        let url = URL(string: "http://127.0.0.1:\(args[3])/v1/chat/completions")!
        let vault = Vault(folder: folder, key: SymmetricKey(size: .bits256))
        func probes(_ name: String) throws -> [Probe] {
            try JSONDecoder().decode([Probe].self, from: Data(contentsOf: URL(filePath: "Resources/Lab/\(name).json")))
        }
        let bank = try probes("screening")
        let final = try probes("regression") + probes("extended")
        let splash = args[7] == "splash"
        let diagnostic = splash && ProcessInfo.processInfo.environment["SPLASH_DIAGNOSTIC"] == "1"
        var run: Campaign
        if FileManager.default.fileExists(atPath: path.path) {
            run = try JSONDecoder().decode(Campaign.self, from: Data(contentsOf: path))
            try run.validate(allowPartial: true)
        } else {
            let hash = args[4]
            let mlx = args[7] == "mlx"
            let source = StudioSource.imported(ModelAsset(id: hash, family: mlx ? "MLX-LM" : "SmolLM2 fixture",
                gguf: !mlx, splash: false, nvfp4: false, recurrent: false))
            var profile = Profile(weights: source.weights, routing: .apex)
            profile.deployment = Deployment(source: source, backend: mlx ? .mlxLM : .llama)
            if !mlx {
                profile.deployment?.batch = 128
                profile.deployment?.microbatch = 64
            }
            var preferences = TunePreferences()
            preferences.explore = splash
            if splash { profile = Profile() }
            let intent = try TuneIntent(baseline: Trial(profile: profile, effort: splash ? .auto : .none), preferences: preferences, diagnosticOnly: diagnostic ? true : nil)
            let pi = ProcessInfo.processInfo
            let device = DeviceStamp(chip: StudioHardware.chip, system: diagnostic ? "warning diagnostic" : "isolated fixture", engineHash: args[5],
                modelHash: hash, cores: pi.activeProcessorCount, gpuCores: StudioHardware.gpuCores,
                bytes: pi.physicalMemory, lowPower: pi.isLowPowerModeEnabled, power: StudioHardware.power, available: [splash ? .tuned : (mlx ? .mlxLM : .llama)])
            let plan = CampaignPlan(version: 5, options: intent.options, goals: intent.goals, device: device, bankHash: try StudioFiles.fingerprint(bank),
                suiteHash: try StudioFiles.fingerprint(final), finalIDs: final.map(\.id),
                toolIDs: final.filter { !($0.tool ?? "").isEmpty }.map(\.id), intent: intent)
            try plan.validate()
            run = Campaign(plan: plan, prior: [])
        }
        guard let job = try run.next(), splash || job.stage == .pilot,
              run.plan.device.modelHash == args[4], run.plan.device.engineHash == args[5],
              run.plan.device.power == StudioHardware.power, run.plan.bankHash == (try StudioFiles.fingerprint(bank)),
              run.plan.suiteHash == (try StudioFiles.fingerprint(final)) else { throw AppFailure("Unexpected block or change in fixture") }
        func stats() async throws -> EngineStats {
            let s = try JSONDecoder().decode(EngineStats.self, from: await Loopback.get(api))
            if diagnostic {
                guard ["normal","warning"].contains(StudioHardware.hostPressure),
                      ["normal","warning"].contains(s.memory_pressure),
                      ["nominal","fair"].contains(StudioHardware.thermal),
                      s.memory_actual.peak_bytes <= Double(22 << 30) else { throw AppFailure("Diagnostic exceeded limit") }
            } else { try StudioHardware.requireHeadroom(s) }
            guard s.effectiveProvider?.matches(job.trial, proof: true) == true else { throw AppFailure("Provider mismatch") }
            return s
        }
        func ask(_ text: String) async throws -> Turn {
            let start = ProcessInfo.processInfo.systemUptime
            var turn = Turn(question: text, mode: .local, effort: job.trial.effort)
            var plan = RequestPlan(turns: [], current: turn)
            plan.observePolicy = true
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try await plan.encoded(using: vault)
            let (bytes, _) = try await Loopback.session.bytes(for: request)
            for try await line in bytes.lines where line.hasPrefix("data:") {
                let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                if data == "[DONE]" {
                    if !splash { try EvidenceChecks.verify(turn.studioTrace, for: job.trial) }
                    return try ChatClient.finish(turn, elapsed: elapsed, purpose: .benchmark)
                }
                let event = try JSONDecoder().decode(StreamEvent.self, from: Data(data.utf8))
                try event.merge(into: &turn, elapsed: elapsed, trace: false)
                if !ChatClient.hasVisibleAnswer(turn.answer) { turn.firstText = nil }
            }
            throw AppFailure("Truncated SSE")
        }
        _ = try await stats()
        let warm = try await ask("Respond only with OK.").seconds!
        var result = TrialResult(trial: job.trial)
        let items = job.stage.full ? final : Array(bank[job.stage.range])
        for position in 0..<job.stage.replyCount {
            let pass = position / items.count
            let item = items[ProbeOrder.index(position, pass: pass, count: items.count)]
            let before = try await stats()
            let answer = try await ask(item.q)
            let s = try await stats()
            if !job.stage.full && answer.seconds! > PilotDeadline.seconds { throw AppFailure("Pilot exceeded deadline") }
            let delta = try splash ? s.splashDelta(from: before, trial: job.trial, actions: answer.actions) : nil
            result.samples.append(TrialSample(prompt: item.id, pass: pass, correct: item.accepts(answer),
                seconds: answer.seconds!, firstText: answer.firstText ?? answer.seconds!,
                peakGiB: s.memory_actual.peak_bytes / 1073741824, decodeRate: answer.speed,
                thermal: s.thermal_state == "unreported" ? StudioHardware.thermal : s.thermal_state, emptyAnswer: answer.answer.isEmpty,
                draftAcceptance: delta?.acceptance, completionTokens: answer.tokens, toolRetries: answer.actions.filter { $0.hasPrefix("Calculation unavailable") }.count,
                outputLimit: answer.actions.contains { $0.hasPrefix("Output limit") },
                trace: answer.studioTrace, visibleSeconds: answer.firstText, splash: delta))
        }
        let settings = try await stats().effectiveProvider!
        let activation = Double(args[6])!
        run.rows.append(StudioRow(job: job, result: result, setupSeconds: activation + warm,
            thermal: StudioHardware.thermal, power: StudioHardware.power, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            execution: ExecutionCost(build: 0, activation: activation, warmup: warm, reused: false), provider: settings))
        print(job.stage.rawValue, run.rows.count, job.trial.profile.engineLabel,
              "hits", result.hits, "mean_ms", result.total * 1000 / Double(result.samples.count))
        try run.validate(allowPartial: true)
        try JSONEncoder().encode(run).write(to: path, options: .atomic)
        if try run.next() == nil {
            try await seal(run, in: folder, diagnostic: diagnostic)
        }
        if splash {
            struct Next: Codable {
                let verification, format, stage: String
                let gpu: Int
            }
            let setting = try run.next().map { job in
                let profile = job.trial.profile
                let recipe = profile.discovery ?? DiscoveryRecipe()
                return Next(verification: recipe.verifyAll ? "all" : "auto",
                    format: profile.compactKV ? "nvfp4" : "int8",
                    stage: job.stage.full ? "confirmation" : "pilot", gpu: recipe.gpu)
            }
            try JSONEncoder().encode(setting).write(to: folder.appending(path: "next.json"))
        }
    }

    private static func seal(_ snapshot: Campaign, in folder: URL, diagnostic: Bool) async throws {
        var run = snapshot
        let path = folder.appending(path: "partial.json")
        let splash = run.plan.intent?.isSplash == true
        run.finished = true
        let db = KnowledgeStore(folder: folder)
        try await db.save(run)
        let sealed = try await db.finished(run.id)
        let report = try sealed.report()
        try JSONEncoder().encode(sealed).write(to: path, options: .atomic)
        try Data(report.summary.utf8).write(to: folder.appending(path: "terminal.txt"))
        print("Sealed replay",report.summary,"reason",report.tuning?.reason ?? "none")
        if splash {
            try JSONEncoder().encode(report).write(to: folder.appending(path: "report.json"))
        }
        guard (splash && !diagnostic) || report.winner == nil else { throw AppFailure("Diagnostic screens cannot authorize a winner") }
    }
}
