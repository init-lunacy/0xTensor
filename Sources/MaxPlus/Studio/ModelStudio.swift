import SwiftUI

enum StudioPage: String, CaseIterable, Identifiable {
    case model = "Model & engine"
    case search = "Search"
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
        case .model: "cpu"
        case .search: "globe"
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
    @Environment(Workspace.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Namespace private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var page: StudioPage
    init(page: StudioPage = .model) { _page = State(initialValue: page) }
    @State private var profile = Profile()
    @State private var effort = Effort.auto
    @State private var weight = Weights.q4g32
    @State private var confirm: Operation?
    @State private var failure: String?
    private var lab: OptimizationLab { store.lab }
    private var engine: Engine { store.engine }
    private var standalone: Bool { engine.standalone }
    private enum Operation: Identifiable {
        case activate(Trial)
        case calibrate(Weights)
        case measure, automatic
        case campaign(Campaign?)
        case resume(Measurement)
        var id: String {
            switch self {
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
            rail.frame(width: 188).background(RailSurface())
            Divider()
            VStack(spacing: 0) {
                HStack {
                    Text(page.rawValue).font(.title2.weight(.semibold))
                    Spacer()
                    if !standalone {
                        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                    }
                }.padding(20)
                Divider()
                Group {
                    switch page {
                    case .autopilot:
                        StudioView(
                            resume: { confirm = .campaign($0) }, apply: { confirm = .activate($0) })
                    case .benchmark: BenchmarkView(bench: lab.benchmark)
                    case .model: ProfileEditor(engine: engine, profile: $profile, effort: $effort)
                    case .search: SearchPreferences()
                    case .automatic:
                        AutoView(openResults: { page = .results }, resume: { confirm = .resume($0) })
                    case .optimize: ExperimentEditor()
                    case .weights:
                        WeightEditor(engine: engine, lab: lab, weight: $weight) { page = .optimize }
                    case .results: Scoreboard { confirm = .activate($0) }
                    case .agents: agents
                    }
                }.id(page).transition(.opacity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(reduce ? nil : Motion.reveal, value: page).disabled(
                        lab.running && page != .results && !(page == .autopilot && lab.studio.active))
                if page == .benchmark {
                    Divider()
                    benchmarkControls
                } else if !standalone {
                    Divider()
                    controls
                }
            }.frame(minWidth: 526, maxWidth: standalone ? .infinity : 526)
                .background(Color(nsColor: .windowBackgroundColor))
        }.frame(minHeight: 620, maxHeight: standalone ? .infinity : 620).tint(Color.iris)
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
    private func studioMessage(_ old: Campaign?) -> String {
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
                Bloom(size: 29, active: lab.running || lab.benchmark.active)
                Text("Model Studio").font(.headline)
            }.padding(.vertical, 15).padding(.leading, 7).padding(.top, standalone ? 18 : 0)
            ForEach(standalone ? [.benchmark, .agents] : StudioPage.allCases) { item in
                if item == .autopilot || item == .agents { Divider().padding(.vertical, 8) }
                RailButton(
                    title: item == .benchmark ? "Benchmarks" : item.rawValue, icon: item.icon,
                    selected: page == item,
                    tint: .iris, scope: navigation
                ) { page = item }
            }
            Spacer()
            if standalone {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Offline", systemImage: "desktopcomputer").font(.headline)
                    Button("Set up local AI…") { store.setup.offline = false }
                        .disabled(lab.benchmark.active)
                }.padding(9)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        EngineDot(engine: engine)
                        Text(engine.label).font(.callout.weight(.medium))
                    }
                    Text(engine.profile.label).font(.caption).foregroundStyle(.secondary)
                    Text(engine.profile.engineLabel).font(.caption).foregroundStyle(.secondary)
                }.padding(9)
            }
        }.padding(12)
    }
    private var agents: some View {
        ResearchView(
            configure: { page = .autopilot },
            legacy: {
                lab.propose()
                if lab.issue == nil { page = .optimize }
            })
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
                Button("Run comparison") { bench.start() }.buttonStyle(.borderedProminent).tint(.iris)
                    .disabled(lab.running)
            }
        }.padding(.horizontal, 19).frame(height: 61)
    }
    private var statusText: String {
        if let issue = lab.issue { return issue }
        if lab.running { return lab.status }
        switch page {
        case .autopilot:
            return lab.studio.showSession
                ? "Local experiments" : "Up to \(lab.studio.total) replies · Local"
        case .automatic: return "Up to \(autoCount) replies · Local"
        case .optimize: return "\(lab.plan.trials.count) candidates · \(lab.plan.count) replies"
        default: return lab.status
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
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
                    case .results: Button("Show runs") { lab.revealRuns() }
                    case .search, .agents, .benchmark: EmptyView()
                    }
                }.buttonStyle(.borderedProminent).tint(.iris).disabled(
                    store.busy || engine.loading || store.importing)
            }
        }.padding(.horizontal, 19).frame(height: 61)
    }
}
