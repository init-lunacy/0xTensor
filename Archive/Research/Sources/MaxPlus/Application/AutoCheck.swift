#if DEBUG
    import AppKit
    @MainActor enum AutoCheck {
        static func audit(_ store: Workspace) async throws {
            guard let url = Bundle.main.url(forResource: "screening", withExtension: "json") else {
                throw AppFailure("Missing independent probes")
            }
            let probes = try JSONDecoder().decode([Probe].self, from: Data(contentsOf: url))
            guard probes.map(\.id) == AdaptiveScreen.ids else { throw AppFailure("Wrong audit bank") }
            defer { store.engine.stop() }
            var done = 0
            if CommandLine.arguments.contains("--repair") {
                let trial = Trial(profile: Profile(routing: .finite), effort: .auto)
                let pilot = Array(probes.prefix(8))
                let row: TrialResult
                if let path = ProcessInfo.processInfo.environment["STUDIO_REPAIR_PARENT"] {
                    row = try JSONDecoder().decode(
                        TrialResult.self, from: Data(contentsOf: URL(filePath: path)))
                    guard row.trial == trial, row.samples.map(\.prompt) == pilot.map(\.id) else {
                        throw AppFailure("The audit needs a recorded Computation pilot.")
                    }
                } else {
                    let timeout = try await store.lab.evaluate(
                        trial, probes: [probes[1]], passes: 1, engine: store.engine,
                        stage: "Deadline audit",
                        done: &done, total: 25, pilotLimit: .milliseconds(300))
                    guard timeout.samples.first?.deadline == true, timeout.hits == 0 else {
                        throw AppFailure("Deadline audit failed.")
                    }
                    row = try await store.lab.evaluate(
                        trial, probes: pilot, passes: 1, engine: store.engine, stage: "Parent",
                        done: &done,
                        total: 25, pilotLimit: .seconds(PilotDeadline.seconds))
                }
                FileHandle.standardOutput.write(try JSONEncoder().encode(row) + Data([10]))
                guard let child = FeedbackSearch.repair([row]) else {
                    throw AppFailure("No repeated tool failures to repair.")
                }
                for bank in [pilot, Array(pilot.dropFirst(3) + pilot.prefix(3))] {
                    try await store.engine.drain()
                    let measured = try await store.lab.evaluate(
                        child.trial, probes: bank, passes: 1, engine: store.engine, stage: "Child",
                        done: &done, total: 25, pilotLimit: .seconds(PilotDeadline.seconds))
                    FileHandle.standardOutput.write(try JSONEncoder().encode(measured) + Data([10]))
                }
                try await store.engine.drain()
                return
            }
            for (index, route) in [Routing.apex, .finite, .finite, .apex].enumerated() {
                let bank = index < 2 ? probes : Array(probes.dropFirst(3) + probes.prefix(3))
                let result = try await store.lab.evaluate(
                    Trial(profile: Profile(routing: route), effort: .auto),
                    probes: bank, passes: 1, engine: store.engine, stage: "Policy audit", done: &done,
                    total: 80)
                FileHandle.standardOutput.write(try JSONEncoder().encode(result) + Data([10]))
                try await store.engine.drain()
            }
        }
        static func run(_ store: Workspace) async {
            func log(_ message: String) { FileHandle.standardOutput.write(Data((message + "\n").utf8)) }
            do {
                guard try !Listener.hasListener() else { throw Listener.conflict }
                store.ready = true
                if CommandLine.arguments.contains("--observe-local") {
                    try await LiveProbeAudit.run(store)
                    log("PASS · Local measurement audit")
                    NSApp.terminate(nil)
                    return
                }
                if CommandLine.arguments.contains("--studio-artifact") {
                    defer { store.engine.stop() }
                    let root = store.engine.root
                    var options = StudioOptions()
                    options.axes = [.selector, .weights]
                    let device = try await Task.detached {
                        try StudioHardware.stamp(options, root: root)
                    }.value
                    let space = try ParameterSpace(options)
                    let group = space.segments[0]
                    guard group.axes == [.selector, .weights],
                        let url = Bundle.main.url(forResource: "screening", withExtension: "json")
                    else { throw AppFailure("Missing audit configuration.") }
                    let trial = try space.trial(group.index([2, 5]))
                    guard let recipe = trial.profile.discovery, recipe.selector == 50,
                        recipe.target?.name == "Mix-v1-22-85-all"
                    else { throw AppFailure("Unexpected registered recipe.") }
                    log("Verifying " + trial.id + " on " + device.chip)
                    try await store.lab.calibrate(.focus, root: root, recipe: recipe)
                    let probes = try JSONDecoder().decode([Probe].self, from: Data(contentsOf: url))
                    var done = 0
                    let row = try await store.lab.evaluate(
                        trial, probes: Array(probes.prefix(1)), passes: 1, engine: store.engine,
                        stage: "Artifact", done: &done, total: 1)
                    guard row.samples.count == 1, row.samples[0].emptyAnswer != true, row.peak > 0 else {
                        throw AppFailure("Missing reply or telemetry.")
                    }
                    try await store.engine.drain()
                    log(
                        "PASS · Studio 3 artifact · " + row.trial.label + " · " + String(row.peak)
                            + " GiB")
                    NSApp.terminate(nil)
                    return
                }
                if CommandLine.arguments.contains("--studio-check") {
                    let studio = store.lab.studio
                    await store.catalog.refreshImports()
                    await studio.refresh()
                    let portfolio = CommandLine.arguments.contains("--portfolio")
                    if portfolio {
                        studio.select(.installed(.focus))
                    } else {
                        guard let id = ProcessInfo.processInfo.environment["STUDIO_IMPORT_ID"],
                            let asset = store.catalog.imports.first(where: { $0.id == id })
                        else { throw AppFailure("Missing test import.") }
                        studio.select(.imported(asset))
                    }
                    studio.options.budget = portfolio ? 4 : 2
                    studio.options.finalists = 1
                    studio.options.protectedRun = false
                    studio.options.axes = portfolio ? [.routing, .cache] : []
                    let pair = CommandLine.arguments.contains("--request-pair") && portfolio
                    if pair {
                        studio.options.backends = [.tuned]
                        studio.options.axes = [.allowance]
                        studio.options.comparison = .always
                        studio.options.budget = 2
                    }
                    studio.start(store)
                    var last = ""
                    while store.lab.running {
                        if store.lab.status != last {
                            last = store.lab.status
                            log(last)
                        }
                        try await Task.sleep(for: .milliseconds(300))
                    }
                    if let issue = store.lab.issue { throw AppFailure(issue) }
                    guard let run = studio.current, run.finished, let report = studio.report,
                        report.winner == nil, run.measured.count == (portfolio && !pair ? 4 : 2)
                    else { throw AppFailure("Incomplete backend audit.") }
                    try run.validate()
                    if pair {
                        guard run.at(.crossover).count == 4, report.study?.controlled?.order.count == 4,
                            run.at(.pilot)[1].execution?.reused == true,
                            run.at(.pilot)[1].result.samples.contains(where: {
                                ($0.trace?.allowance ?? 100) != 100
                                    && ($0.trace?.forwardedTokens ?? 0) > 0
                            })
                        else {
                            throw AppFailure("The adaptive request budget was not exercised.")
                        }
                    }
                    for r in run.rows {
                        log(
                            "\(r.job.stage.rawValue) · \(r.result.id) · \(r.result.hits)/\(r.result.samples.count) · \(r.result.total)s"
                        )
                    }
                    log("PASS · Studio 3 backend audit")
                    NSApp.terminate(nil)
                    return
                }
                if CommandLine.arguments.contains("--audit-discovery") {
                    try await audit(store)
                    log("PASS · Routing audit")
                    NSApp.terminate(nil)
                    return
                } else if CommandLine.arguments.contains("--smoke-discovery") {
                    try await store.lab.verifyDiscovery(store.engine)
                    log("PASS · Discovery live check")
                    NSApp.terminate(nil)
                    return
                } else if CommandLine.arguments.contains("--discover") {
                    store.lab.options = AutoOptions(depth: .discovery, finalists: 1).protected
                    store.lab.autoTune(in: store)
                } else if CommandLine.arguments.contains("--full-grid") {
                    store.lab.options = AutoOptions(
                        depth: .exhaustive, finalists: 3, buildNew: true, repeatFinal: true,
                        recheck: true, protectRegression: true, adaptive: true)
                    if let file = ProcessInfo.processInfo.environment["STUDIO_CONTINUE"] {
                        let saved = try JSONDecoder().decode(
                            Measurement.self, from: Data(contentsOf: URL(filePath: file)))
                        guard saved.automatic?.options == store.lab.options else {
                            throw AppFailure("The checkpoint does not match this grid.")
                        }
                        store.lab.autoTune(in: store, continuing: saved)
                    } else {
                        store.lab.autoTune(in: store)
                    }
                } else {
                    guard let file = ProcessInfo.processInfo.environment["STUDIO_BASELINE"] else {
                        throw AppFailure("Missing baseline file.")
                    }
                    let reference = try JSONDecoder().decode(
                        Measurement.self, from: Data(contentsOf: URL(filePath: file)))
                    if CommandLine.arguments.contains("--repeat-control") {
                        try reference.validateReplay()
                        guard reference.plan.corpus == .combined,
                            reference.plan.trials == [AutoSelection.baseline]
                        else {
                            throw AppFailure("Expected the full Max Plus control.")
                        }
                        store.lab.plan = reference.plan
                        store.lab.run(in: store)
                    } else {
                        store.lab.options.finalists = 2
                        store.lab.autoTune(in: store, baseline: reference)
                    }
                }
                var previous = ""
                while store.lab.running {
                    if previous != store.lab.status {
                        previous = store.lab.status
                        log(previous)
                    }
                    try await Task.sleep(for: .milliseconds(250))
                }
                if let issue = store.lab.issue { throw AppFailure(issue) }
                guard let run = store.lab.report, run.finished else {
                    throw AppFailure("Incomplete run")
                }
                for row in run.results {
                    log("\(row.id) \(row.hits)/\(row.samples.count) · \(row.total) seconds")
                }
                log("PASS · " + store.lab.status)
            } catch { log("FAIL · " + error.localizedDescription) }
            NSApp.terminate(nil)
        }
    }
#endif
