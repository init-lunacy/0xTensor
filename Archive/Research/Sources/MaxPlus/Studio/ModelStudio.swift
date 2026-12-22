import SwiftUI

enum StudioPage: String, CaseIterable, Identifiable {
    case guided = "Optimize on this Mac"
    case evidence = "Verified results"
    case model = "Model & engine"
    case search = "Search"
    case placement = "Voice placement"
    case autopilot = "Autopilot"
    case benchmark = "Optimizer Bench"
    case automatic = "Auto Tune"
    case optimize = "Optimize"
    case weights = "Weight editor"
    case results = "Results"
    case agents = "Agent research"
    var id: Self { self }
    var icon: String {
        switch self {
        case .guided: "scope"
        case .evidence: "chart.xyaxis.line"
        case .model: "cpu"
        case .search: "globe"
        case .placement: "iphone.and.arrow.forward"
        case .autopilot: "point.3.connected.trianglepath.dotted"
        case .benchmark: "gauge.with.dots.needle.67percent"
        case .automatic: "wand.and.stars"
        case .optimize: "slider.horizontal.3"
        case .weights: "square.stack.3d.up"
        case .results: "chart.bar"
        case .agents: "arrow.left.arrow.right"
        }
    }
}

struct ModelStudio: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var page: StudioPage
    @State private var advanced = false
    init(page: StudioPage = .guided) { _page = State(initialValue: page) }
    @State private var profile = Profile()
    @State private var effort = Effort.auto
    @State private var weight = Weights.q4g32
    @State private var confirm: Operation?
    @State private var failure: String?
    private var lab: OptimizationLab { store.lab }
    private var engine: Engine { store.engine }
    private var standalone: Bool { engine.standalone }
    private enum Operation: Identifiable {
        case proof(ProfileProof)
        case tune(TuneIntent)
        case verified(UUID, Trial)
        case revert
        case activate(Trial)
        case calibrate(Weights)
        case measure, automatic
        case campaign(Campaign?)
        case resume(Measurement)
        var id: String {
            switch self {
            case .proof: "Compare profiles"
            case .tune: "Start Auto Tune"
            case .verified: "Apply verified profile"
            case .revert: "Restore previous selection"
            case .activate: "Switch profile"
            case .calibrate: "Build checkpoint"
            case .campaign(let run): run == nil ? "Start Autopilot" : "Resume Autopilot"
            case .automatic: "Start Auto Tune"
            case .measure: "Run comparison"
            case .resume: "Resume screening"
            }
        }
    }
    var body: some View {
        HStack(spacing: 0) {
            rail.railTrack().frame(width: 190).background(RailSurface())
            Divider()
            VStack(spacing: 0) {
                HStack {
                    Text(page.rawValue).font(ui.type.modelTitle).tracking(-0.4)
                    Spacer()
                    if !standalone && ![.model, .guided].contains(page) {
                        Text(store.engineStatus.model).font(ui.type.annotation).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    if !standalone {
                        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                    }
                }.padding(.horizontal,20).frame(height:54)
                Divider()
                GeometryReader { bounds in
                    HStack(spacing: 0) {
                        detail
                        if bounds.size.width >= 824 && !standalone {
                            Divider()
                            StudioInspector(page: $page).frame(width: 258)
                        }
                    }
                }
                if lab.running && lab.live.count > 0 {
                    Divider()
                    MeasurementStrip(data: lab.live).padding(.horizontal, 19).padding(.vertical, 8)
                }
                Divider()
                if page == .benchmark { benchmarkControls }
                else if !standalone && page != .placement { controls }
            }.frame(minWidth: 526, maxWidth: .infinity)
                .background(InterfaceTheme.canvas)
        }.frame(minHeight: 580, maxHeight: .infinity).tint(ui.accent)
            .onChange(of: store.studioDestination, initial: true) { _, target in
                if !standalone, let target {
                    page = target
                    store.studioDestination = nil
                }
            }
            .onChange(of: store.effort) { _, next in
                if !lab.running { effort = next }
            }
            .onChange(of: engine.profile) { _, next in
                if !lab.running { profile = next }
            }
            .onChange(of: page, initial: true) { _, target in
                if ![.guided, .evidence].contains(target) { advanced = true }
            }
            .onDisappear { lab.benchmark.cancel() }
            .onChange(of: page) { _, page in if page != .benchmark { lab.benchmark.cancel() } }
            .onAppear {
                guard !standalone else { return }
                lab.loadLastRun()
                profile = engine.profile
                effort = store.effort
                if lab.running { page = lab.studio.active ? .autopilot : .results }
            }
            .onChange(of: lab.running) { _, active in
                if !active {
                    profile = engine.profile
                    effort = store.effort
                }
            }
            .alert(
                confirm?.id ?? "Confirm",
                isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                presenting: confirm
            ) { op in
                Button("Cancel", role: .cancel) {}
                Button(op.id) {
                    switch op {
                    case .campaign(let prior): lab.studio.start(store, resuming: prior)
                    case .tune(let intent):
                        page = .evidence
                        lab.studio.start(store, tuning: intent)
                    case .proof(let proof):
                        page = .evidence
                        lab.studio.start(store, comparison: proof)
                    case .verified(let id, let trial): lab.applyVerified(runID: id, trial: trial, in: store)
                    case .revert: lab.revert(in: store)
                    case .activate(let trial): lab.use(trial, in: store)
                    case .calibrate(let choice): lab.build(choice, in: store)
                    case .automatic:
                        page = .results
                        lab.autoTune(in: store)
                    case .resume(let partial):
                        page = .results
                        lab.autoTune(in: store, continuing: partial)
                    case .measure:
                        page = .results
                        lab.run(in: store)
                    }
                }
            } message: { op in
                switch op {
                case .campaign(let prior):
                    Text(studioMessage(prior))
                case .tune(let intent): Text(intent.confirmation)
                case .proof(let proof): Text(proof.confirmation)
                case .verified(_, let trial):
                    Text("Use \(trial.label) · \(trial.profile.engineLabel) by default. The local service may restart. The previous profile and effort will be kept for Revert.")
                case .revert: Text("Restore the previous model and effort. This can restart the shared engine.")
                case .activate(let t):
                    Text(
                        "Use \(t.profile.label), \(t.profile.engineLabel), \(t.effort.label) by default. A model change restarts the shared web service."
                    )
                case .calibrate:
                    Text(
                        "Temporarily stop the engine and build a separate local checkpoint. This uses disk space and leaves your existing weights intact."
                    )
                case .automatic:
                    Text(
                        "Run up to \(autoCount) measured local replies and warm-ups. The shared engine restarts during the run. Keep web chats idle. \(lab.options.depth == .discovery ? "Build separate weight and draft copies. " : lab.options.buildNew && lab.options.depth != .focused ? "Missing calibrated variants will be built. " : "")Your current profile will be restored."
                    )
                case .resume(let partial):
                    if let saved = partial.automatic {
                        Text(
                            "Reuse completed screening from \(partial.date.formatted()) with the saved \(saved.options.depth.label) settings. Repeat both baselines and all finalists. The engine will restart. \(saved.options.buildNew ? "Missing weight copies will be built. " : "")Keep web chats idle. Your current profile will be restored."
                        )
                    }
                case .measure:
                    Text(
                        "Run \(lab.plan.count) measured replies plus warm-ups. Missing calibrated variants will be built. Keep the web client idle. The engine may restart and will return to your current profile. Applying a winner is optional."
                    )
                }
            }
            .alert(
                "Check the plan",
                isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(failure ?? "")
            }
    }
    private var detail: some View {
        Group {
            switch page {
            case .guided:
                GuidedStudio(tune: { confirm = .tune($0) }, compare: { confirm = .proof($0) }, revert: { confirm = .revert },
                             advanced: {
                                 lab.studio.select(engine.profile.deployment?.source ?? .installed(engine.profile.weights))
                                 lab.studio.options.protectedRun = true
                                 lab.studio.limits.permitEdits = false
                                 lab.studio.showSession = false
                                 page = .autopilot
                             })
            case .autopilot, .evidence:
                StudioView(historyOnly: page == .evidence, resume: { confirm = .campaign($0) },
                           apply: { confirm = .verified($0, $1) }, repeatTune: { confirm = .tune($0) })
            case .benchmark: BenchmarkView(bench: lab.benchmark)
            case .model: ProfileEditor(engine: engine, profile: $profile, effort: $effort)
            case .search: SearchPreferences()
            case .placement: SettingsList { PlacementSettings() }
            case .automatic:
                AutoView(openResults: { page = .results }, resume: { confirm = .resume($0) })
            case .optimize: ExperimentEditor()
            case .weights:
                WeightEditor(engine: engine, lab: lab, weight: $weight) { page = .optimize }
            case .results: Scoreboard(configure: { page = .optimize }) { confirm = .activate($0) }
            case .agents: agents
            }
        }.id(page).transition(.identity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .disabled(
                lab.running && page != .results && !([.evidence, .autopilot].contains(page) && lab.studio.active))
    }

    private func studioMessage(_ old: Campaign?) -> String {
        if let intent = old?.plan.intent {
            return "Keep the time already spent and repeat all matched blocks. " + intent.confirmation
        }
        if let proof = old?.plan.proof { return "Recheck the saved screening prefix. " + proof.confirmation }
        let options = old?.plan.options ?? lab.studio.options
        return
            "\(options.source.title) · \(options.method.rawValue) · up to \(options.replyLimit) local replies plus warm-ups. "
            + (options.research.map { "Research · \($0.title) (\($0.id.prefix(10))). " } ?? "")
            + (options.protectedRun
                ? "Repeat both Max Plus controls and the 106 questions with the original 14 and required tools protected. "
                : "Screening only. No winner will be applied. ")
            + (options.tuning?.permitEdits == true && options.axes.contains(.weights)
                && options.source.edits
                ? "Separate weight copies may use extra disk space. " : "")
            + "Connect power and leave web chats idle. Studio restores the previous profile."
    }
    private var rail: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 9) {
                if lab.running || lab.benchmark.active {
                    MatrixMark(.optimizing, scale: .compact, value: lab.running ? lab.progress : 0)
                } else { PrecisionMark(size:16) }
                Text("Model Studio").font(.headline)
            }.padding(.vertical, 15).padding(.leading, 7).padding(.top, standalone ? 18 : 0)
            if !standalone {
                RailButton(title: "Optimize", icon: StudioPage.guided.icon, selected: page == .guided) { page = .guided }
                RailButton(title: "Results", icon: StudioPage.evidence.icon, selected: page == .evidence) { page = .evidence }
                Divider().padding(.vertical, ui.layout.small)
                RailButton(title: "Advanced", icon: advanced ? "chevron.down" : "chevron.right", selected: false) {
                    withAnimation(ui.motion.reveal) { advanced.toggle() }
                }
            }
            if standalone || advanced {
                ScrollView {
                    VStack(spacing: ui.layout.tight) {
                        ForEach(standalone ? [.benchmark, .agents] : StudioPage.allCases.filter { ![.guided, .evidence].contains($0) }) { item in
                            RailButton(title: item == .optimize ? "Manual comparison" : item == .results ? "Classic results" : item.rawValue,
                                       icon: item.icon, selected: page == item) { page = item }
                        }
                    }
                }.scrollBounceBehavior(.basedOnSize)
            }
            Spacer()
            if standalone {
                VStack(alignment: .leading, spacing: ui.layout.small) {
                    Label("Offline", systemImage: "desktopcomputer").font(.headline)
                    Button("Set up local AI…") { store.setup.offline = false }
                        .disabled(lab.benchmark.active)
                }.padding(9)
            } else {
                VStack(alignment: .leading, spacing: ui.layout.tight) {
                    HStack {
                        EngineDot(state: engine.status.state)
                        Text(engine.label).font(.callout.weight(.medium))
                    }
                    if page != .guided {
                        Text(store.engineStatus.model).font(.caption).foregroundStyle(.secondary)
                        Text(engine.profile.engineLabel).font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(StudioHardware.chip).font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(9)
            }
        }.padding(ui.layout.inset)
    }
    private var agents: some View {
        ResearchView(
            configure: { page = .autopilot },
            legacy: {
                lab.propose()
                if lab.issue == nil { page = .optimize }
            }, tune: { confirm = .tune($0) })
    }
    private var autoCount: Int {
        let available = Set(Weights.allCases.filter { $0.available(engine.root) })
        return lab.options.protected.requestCount(
            lab.options.protected.candidates(available: available).count)
    }
    private var benchmarkControls: some View {
        let bench = lab.benchmark
        return HStack {
            Text("\(bench.count * BenchmarkResult.methods.count) simulated campaigns").font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            if bench.active {
                Button("Stop") { bench.cancel() }
            } else {
                if bench.result != nil { Button("Export…") { bench.export() } }
                Button("Run comparison") { bench.start() }.buttonStyle(PrimaryAction()).tint(ui.accent)
                    .disabled(lab.running)
            }
        }.padding(.horizontal, 19).frame(minHeight: 56).background(InterfaceTheme.surface)
    }
    private var statusText: String {
        if let issue = lab.issue { return issue }
        if lab.running { return lab.status }
        switch page {
        case .autopilot:
            return lab.studio.showSession
                ? "Local experiments" : "Up to \(lab.studio.total) replies · Local"
        case .results:
            guard let run = lab.report else { return "No completed comparisons" }
            return "\(run.results.count) profiles · " + (run.finished ? "Completed" : "Partial results")
        case .model: return engine.online && !engine.owns ? "Connected to an external engine" : engine.label
        case .automatic: return "Up to \(autoCount) replies · Local"
        case .optimize: return "\(lab.plan.trials.count) candidates · \(lab.plan.count) replies"
        default: return lab.status
        }
    }

    private var controls: some View {
        HStack(spacing: ui.layout.inset) {
            VStack(alignment: .leading, spacing: 4) {
                if lab.live.best != nil && !lab.running && lab.issue == nil {
                    RecordMark()
                }
                Text(statusText)
                    .font(.callout).lineLimit(3).foregroundStyle(
                        lab.issue == nil ? Color.secondary : .orange
                    )
                    .help(lab.issue ?? lab.status)
                if lab.running { ProgressView(value: lab.progress).progressViewStyle(.linear) }
            }
            Spacer(minLength: 0)
            if lab.running {
                Button("Stop") { lab.cancel() }
            } else {
                Group {
                    switch page {
                    case .model:
                        Button("Apply…") { confirm = .activate(Trial(profile: profile, effort: effort)) }
                    case .weights:
                        Button(weight.available(engine.root) ? "Verify build…" : "Build copy…") {
                            confirm = .calibrate(weight)
                        }
                    case .autopilot:
                        if lab.studio.showSession {
                            Button("Configure") { lab.studio.showSession = false }
                        } else {
                            Button("Start Autopilot…") { confirm = .campaign(nil) }.disabled(
                                lab.studio.space == nil)
                        }
                    case .automatic: Button("Auto Tune…") { confirm = .automatic }
                    case .optimize:
                        Button("Compare…") {
                            do {
                                try lab.plan.validate()
                                confirm = .measure
                            } catch { failure = error.localizedDescription }
                        }
                    case .results:
                        if lab.report != nil { Button("Show runs") { lab.revealRuns() } }
                    case .guided: EmptyView()
                    case .evidence:
                        if lab.canRevert { Button("Revert…") { confirm = .revert } }
                    case .search, .agents, .placement, .benchmark: EmptyView()
                    }
                }.buttonStyle(PrimaryAction()).tint(ui.accent).disabled(
                    store.busy || engine.loading || store.importing || store.catalog.switching || lab.benchmark.active)
            }
        }.padding(.horizontal, 19).frame(minHeight: 56).background(InterfaceTheme.surface)
    }
}
