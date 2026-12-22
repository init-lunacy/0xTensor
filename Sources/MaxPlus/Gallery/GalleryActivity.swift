#if DEBUG
    import SwiftUI

    struct GalleryActivity: View {
        @Environment(\.tensorTheme) private var ui
        @State private var category: PresenceCategory? = .catalog
        @State private var outcome: PresenceOutcome?
        init(outcome: PresenceOutcome? = nil) { _outcome = State(initialValue: outcome) }
        @State private var activity = PresenceState.idle
        @State private var state = EngineStatus.State.ready
        @State private var locked = false
        @State private var progress = 0.64
        @State private var showDetails = false
        @State private var id = UUID()

        var body: some View {
            let status = sampleEngine
            let event = category.map {
                PresenceActivity(id: id, category: $0, progress: progress, outcome: outcome)
            }
            let signal = PresenceSignal(
                state: activity, activity: event, engine: status.state, locked: locked)
            SettingsGroup("Simulate an operation") {
                VStack(spacing: ui.layout.inset) {
                    HStack {
                        Picker("Operation", selection: $category) {
                            Text("None").tag(PresenceCategory?.none)
                            ForEach(PresenceCategory.allCases, id: \.self) {
                                Text($0.label).tag(Optional($0))
                            }
                        }
                        if category != nil {
                            Picker("Outcome", selection: $outcome) {
                                Text("Running").tag(PresenceOutcome?.none)
                                ForEach(PresenceOutcome.allCases, id: \.self) {
                                    Text($0.rawValue.capitalized).tag(Optional($0))
                                }
                            }
                        } else {
                            Picker("Activity", selection: $activity) {
                                ForEach(PresenceState.allCases, id: \.self) {
                                    Text($0.label).tag($0)
                                }
                            }
                        }
                    }
                    HStack {
                        Picker("Engine", selection: $state) {
                            ForEach(EngineStatus.State.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        Toggle("Locked", isOn: $locked).toggleStyle(.switch)
                    }
                    if category != nil && outcome == nil {
                        Slider(value: $progress, in: 0...1) { Text("Progress") }
                    }
                }.padding(ui.layout.padding)
            }
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: ui.layout.section) {
                    Text("Menu bar").font(.headline)
                    HStack {
                        StatusBloom(signal: signal)
                        Text(signal.label)
                    }.padding(.horizontal, 12).padding(.vertical, 6).background(ui.mist, in: Capsule())
                    VStack(alignment: .leading, spacing: 16) {
                        PresenceHeader(signal: signal) { showDetails.toggle() }
                        if locked {
                            Text("Open 0xTensor to unlock your workspace.").foregroundStyle(.secondary)
                        } else {
                            EngineMetrics(status: status, signal: signal)
                            if showDetails {
                                Label(status.connection, systemImage: "desktopcomputer")
                                if let limit = status.budget { LabeledContent("Budget", value: limit) }
                            }
                        }
                    }.padding(18).frame(width: InterfaceTheme.Layout.quickMenuWidth)
                        .tensorSurface(.surface, fill: ui.panel, border: ui.border)
                }
                VStack(alignment: .leading, spacing: 20) {
                    Text("Top of display").font(.headline)
                    Group {
                        if signal.showsPanel {
                            PresenceCapsule(signal: signal)
                        } else {
                            Text("Hidden").foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, minHeight: 94).tensorSurface(.surface, fill: ui.mist)
                    Text("Notification copy").font(.headline)
                    if !locked, let event, event.outcome == .succeeded || event.outcome == .failed {
                        HStack {
                            PrecisionMark(size: 38)
                            VStack(alignment: .leading) {
                                Text("0xTensor").bold()
                                Text(event.notificationBody)
                            }
                        }.padding(ui.layout.padding).tensorSurface(
                            .card, fill: ui.panel, border: ui.border)
                    } else {
                        Text("No alert for this state.").foregroundStyle(.secondary)
                    }
                    Text(
                        "macOS controls delivery and appearance. Try a successful or failed operation to preview the text."
                    )
                    .font(.caption).foregroundStyle(.secondary).fixedSize(
                        horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.animation(ui.motion.reveal, value: signal.label)
        }

        private var sampleEngine: EngineStatus {
            let phase: Engine.Phase =
                switch state {
                case .connecting: .checking
                case .stopped: .stopped
                case .failed: .failed("Sample failure")
                case .loading: .loading
                case .idle, .restoring, .ready: .online
                }
            let stats = EngineStats.preview(state)
            return EngineStatus(profile: Profile(), phase: phase, stats: stats, owns: phase == .online)
        }
    }
#endif
