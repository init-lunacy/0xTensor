#if DEBUG
    import AppKit
    /// End-to-end exercise of the signed helpers, actual Studio controller and live service.
    /// No history, microphone, external tools, or profile changes. Requires vacant ports.
    @MainActor enum LabCheck {
        static func run(_ store: Workspace) async {
            let engine = store.engine
            let lab = store.lab
            func log(_ message: String) { FileHandle.standardOutput.write(Data((message + "\n").utf8)) }
            func ready() async throws {
                while engine.loading { try await Task.sleep(for: .milliseconds(200)) }
                guard engine.online && engine.owns else {
                    throw AppFailure("Launch failed \(engine.phase)")
                }
            }
            func wait() async throws {
                var before = ""
                while lab.running {
                    if lab.status != before {
                        log(lab.status)
                        before = lab.status
                    }
                    try await Task.sleep(for: .milliseconds(500))
                }
                if let issue = lab.issue { throw AppFailure(issue) }
                log(lab.status)
            }
            do {
                guard try !Listener.hasListener() else { throw Listener.conflict }
                store.ready = true
                engine.start(Profile(), requireVacant: true)
                try await ready()
                log("Owned default is ready")
                if CommandLine.arguments.contains("--build-copy") {
                    lab.build(.q4g32, in: store)
                    try await wait()
                    log(lab.buildSummary ?? "Missing summary")
                }
                lab.plan = Experiment()
                lab.run(in: store)
                try await wait()
                guard let report = lab.report, report.finished, report.results.count == 2 else {
                    throw AppFailure("Incomplete comparison")
                }
                for result in report.results {
                    log(
                        "\(result.id) · \(result.hits)/\(result.samples.count) · median \(result.median)"
                    )
                }
                let weights: Weights = Weights.q4g32.available(engine.root) ? .q4g32 : .imprint
                lab.plan.weights = [weights]
                lab.plan.runtimes = [.stock]
                lab.plan.formats = [true]
                lab.plan.efforts = [.auto]
                lab.run(in: store)
                try await wait()
                guard engine.online, engine.profile == Profile(), lab.report?.finished == true else {
                    throw AppFailure("Profile restoration failed")
                }
                log("PASS · variant and restore")
            } catch { log("FAIL · \(error.localizedDescription)") }
            NSApp.terminate(nil)
        }
    }
#endif
