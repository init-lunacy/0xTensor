#if DEBUG
    import SwiftUI

    /// The rehearsal has its own clock. It never reads the user's engine or changes preferences.
    struct GalleryTransitions: View {
        @Environment(\.tensorTheme) private var ui
        enum Scene: String, CaseIterable {
            case idle = "Idle"
            case loading = "Loading"
            case ready = "Ready"
            case thinking = "Thinking"
            case working = "Tool"
            case failure = "Interrupt"
            case assembling = "Assemble"
            case done = "Result"
            var engine: EngineBloomState {
                let state: EngineStatus.State =
                    self == .idle ? .idle : self == .loading ? .loading : .ready
                return EngineBloomState(
                    EngineStatus(
                        profile: Profile(), phase: self == .loading ? .loading : .online,
                        stats: .preview(state), owns: true), thinking: self == .thinking)
            }
        }
        @State var scene = Scene.working
        @State private var playback: UUID?
        @State private var fast = false
        @State private var expanded = true
        @State private var pressure = false
        @State private var pulse = 0
        @State private var started = Date()

        private var data: Turn {
            let active = scene == .working || scene == .thinking
            let interrupted = scene == .failure
            let showing = scene == .done || scene == .assembling
            var turn = Turn(
                date: started, question: "Compare four local runs", mode: .local, effort: .auto,
                answer: showing ? "Run 04 had the lowest latency." : "",
                work: scene == .working ? .tool : .thinking,
                firstText: showing ? 2.7 : nil,
                state: interrupted ? .failed : (active || scene == .assembling) ? .sending : .complete)
            turn.steps = [
                .init(work: .reading, start: 0, duration: 0.63),
                .init(work: .thinking, start: 0.63, duration: scene == .thinking ? nil : 1.2),
            ]
            if scene != .thinking {
                turn.steps?.append(.init(work: .tool, start: 1.83, duration: showing ? 0.87 : nil))
            }
            return turn
        }

        var body: some View {
            SettingsGroup(
                "Transition rehearsal",
                note:
                    "Synthetic data. Select any state to interrupt playback. Fast mode tests retargeting."
            ) {
                VStack(spacing: 15) {
                    HStack {
                        Toggle("Fast", isOn: $fast).toggleStyle(.checkbox)
                        Toggle("Memory pressure", isOn: $pressure).toggleStyle(.checkbox)
                        Spacer()
                        Button("Copy feedback") { pulse &+= 1 }
                        Button(playback == nil ? "Play sequence" : "Stop") {
                            if playback == nil {
                                playback = UUID()
                            } else {
                                playback = nil
                                scene = .failure
                            }
                        }.buttonStyle(PrimaryAction())
                    }
                    Picker(
                        "Stage",
                        selection: Binding(
                            get: { scene },
                            set: {
                                playback = nil
                                scene = $0
                            })
                    ) {
                        ForEach(Scene.allCases, id: \.self) { s in Text(s.rawValue) }
                    }.labelsHidden().pickerStyle(.segmented)
                }.padding(ui.layout.padding)
            }
            let state = scene.engine
            HStack(spacing: 18) {
                EngineBloom(state: pressure ? constrained : state, size: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Max Plus").font(.headline)
                    Text(pressure ? "Memory pressure" : state.phase.label).font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("Sample session").font(ui.type.metricLabel).foregroundStyle(.secondary)
            }.padding(.horizontal, 8)
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                if [.idle, .loading, .ready].contains(scene) {
                    WelcomeBloom(size: 146, state: state)
                        .frame(maxWidth: .infinity)
                } else {
                    let turn = data
                    ReplyBody(activity: ResponseActivity(turn: turn), expanded: $expanded) {
                        ExecutionHistory(steps: turn.steps ?? [], state: turn.state)
                            .padding(10).tensorSurface(.inset, fill: ui.mist)
                    } answer: {
                        Text(turn.answer).textSelection(.enabled)
                    }
                    .environment(\.rebuildingReply, scene == .thinking)
                    if scene == .failure {
                        HStack {
                            Label("Calculation interrupted", systemImage: "exclamationmark.circle")
                            Button("Retry") {
                                playback = nil
                                started = .now
                                scene = .thinking
                            }
                        }
                    }
                    if scene == .assembling {
                        WidgetAssembly(kind: .chart)
                    } else if scene == .done {
                        WidgetPlot(
                            points: [2.5, 1.7, 2.1, 1.3].enumerated().map {
                                WidgetDatum(
                                    id: String($0.offset), label: "Run 0\($0.offset+1)",
                                    value: $0.element)
                            }, style: "bar", unit: "s", title: "Latency")
                    }
                }
            }.copyPulse(pulse).animation(ui.motion.widgetChange, value: scene == .done)
                .task(id: playback) {
                    guard let ticket = playback else { return }
                    for next in [
                        Scene.idle, .loading, .ready, .thinking, .working, .failure, .thinking, .working,
                        .assembling, .done,
                    ] {
                        guard !Task.isCancelled, playback == ticket else { return }
                        if next == .thinking { started = Date() }
                        scene = next
                        do { try await Task.sleep(for: .milliseconds(fast ? 115 : 1250)) } catch {
                            return
                        }
                    }
                    if playback == ticket { playback = nil }
                }
        }
        private var constrained: EngineBloomState {
            var stats = EngineStats.preview(.ready)
            stats.memory_pressure = "warning"
            return EngineBloomState(
                EngineStatus(profile: Profile(), phase: .online, stats: stats, owns: true))
        }
    }
#endif
