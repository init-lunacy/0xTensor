#if DEBUG
    import AppKit
    /// Fixed local trials. No chat history, profile selection, preference writes or promotions.
    @MainActor enum LiveProbeAudit {
        static func run(_ store: Workspace) async throws {
            defer { store.engine.stop() }
            var o = StudioOptions.current
            o.backends = [.tuned]
            o.axes = [.cache, .allowance]
            let space = try Domain(o).space
            guard space.count == 9 else { throw AppFailure("Unexpected audit space.") }
            let url = Bundle.main.url(forResource: "screening", withExtension: "json")!
            let old = try JSONDecoder().decode([Probe].self, from: Data(contentsOf: url))
            let panel = ProbeFamily.initial.map { $0.make(seed: 42, stage: 0, level: 1) }
            if CommandLine.arguments.contains("--follow-up") {
                try await followUp(store, space: space)
                return
            }
            let sequence = [0, 3, 2, 2, 3, 0]
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            var done = 0
            for (round, id) in sequence.enumerated() {
                let trial = try space.trial(id)
                let reverse = round >= 3
                let questions = reverse ? Array(panel.dropFirst(3) + panel.prefix(3)) : panel
                let (samples, phases) = try await store.lab.measureTrial(
                    trial, probes: questions, passes: 1, engine: store.engine,
                    stage: "Local calibration", done: &done, total: 72,
                    pilotLimit: .seconds(PilotDeadline.seconds), measurePhases: true)
                let row = StudioRow(
                    job: JobSpec(stage: .pilot, index: id, trial: trial), result: samples,
                    setupSeconds: (phases?.activation ?? 0)
                        + (phases?.warmup ?? 0),
                    thermal: StudioHardware.thermal, power: StudioHardware.power,
                    lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                    execution: phases)
                try EvidenceChecks.validate(row)
                FileHandle.standardOutput.write(try encoder.encode(row) + Data([10]))
                if !reverse {
                    let reference = try await store.lab.measureTrial(
                        trial, probes: Array(old.prefix(8)), passes: 1, engine: store.engine,
                        stage: "Earlier screen", done: &done, total: 72,
                        pilotLimit: .seconds(PilotDeadline.seconds), measurePhases: true)
                    FileHandle.standardOutput.write(try encoder.encode(reference.result) + Data([10]))
                }
            }
            try await store.engine.drain()
        }

        static func followUp(_ store: Workspace, space: ParameterSpace) async throws {
            let design = QuestionDesign(seed: 42)
            let source = FileHandle.standardInput.readData(ofLength: 1 << 20)
            let pilots = try JSONDecoder().decode([StudioRow].self, from: source)
            guard pilots.map(\.job.index) == [0, 3, 2],
                pilots.allSatisfy({
                    $0.job.stage == .pilot && $0.result.samples.map(\.prompt) == design.pilots
                })
            else { throw AppFailure("Invalid audit prefix") }
            let pool = Dictionary(uniqueKeysWithValues: design.pool.map { ($0.id, $0) })
            var history = pilots
            var done = 0
            for stage in [Stage.cut, .check] {
                guard let ids = design.questions(for: stage, in: history) else {
                    throw AppFailure("No probes")
                }
                let items = ids.compactMap { pool[$0] }
                guard items.count == 6 else { throw AppFailure("Incomplete audit") }
                for id in stage == .cut ? [0, 3, 2] : [2, 3, 0] {
                    let trial = try space.trial(id)
                    let (samples, phases) = try await store.lab.measureTrial(
                        trial, probes: items, passes: 1, engine: store.engine,
                        stage: "Independent checks", done: &done, total: 36,
                        pilotLimit: .seconds(QuestionDesign.followUpSeconds(pilots)), measurePhases: true
                    )
                    let row = StudioRow(
                        job: JobSpec(stage: stage, index: id, trial: trial, screen: ids),
                        result: samples, setupSeconds: (phases?.activation ?? 0) + (phases?.warmup ?? 0),
                        thermal: StudioHardware.thermal, power: StudioHardware.power,
                        lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, execution: phases)
                    try EvidenceChecks.validate(row)
                    history.append(row)
                    FileHandle.standardOutput.write(try JSONEncoder().encode(row) + Data([10]))
                }
            }
            try await store.engine.drain()
        }
    }
#endif
