#if DEBUG
    import SwiftUI

    struct GalleryResponses: View {
        @Environment(\.tensorTheme) private var ui
        @State private var expanded = false
        @State private var stage = Step.thinking
        @State private var playback: UUID?
        @State private var started = Date()
        @State private var revision = 0
        @State private var showDetails = true

        private enum Step: String, CaseIterable {
            case thinking = "Think"
            case search = "Search"
            case read = "Read"
            case calculate = "Calculate"
            case answer = "Answer"
            case complete = "Done"
            case stopped = "Stop"
            case failed = "Fail"

            var work: Turn.Work? {
                switch self {
                case .thinking: .thinking
                case .search: .search
                case .read: .reading
                case .calculate: .tool
                default: nil
                }
            }

            var state: Turn.State {
                switch self {
                case .complete: .complete
                case .stopped: .stopped
                case .failed: .failed
                default: .sending
                }
            }
        }

        var body: some View {
            SettingsGroup(
                "Response activity",
                note: "Sample reply. Switch stages during playback to test interruptions."
            ) {
                VStack(alignment: .leading, spacing: ui.layout.inset) {
                    HStack {
                        Picker(
                            "Stage",
                            selection: Binding(
                                get: { stage },
                                set: { value in
                                    playback = nil
                                    if value.work != nil && stage.work == nil { started = Date() }
                                    stage = value
                                })
                        ) {
                            ForEach(Step.allCases, id: \.self) { Text($0.rawValue) }
                        }.labelsHidden().pickerStyle(.segmented)
                        Button(playback == nil ? "Replay" : "Stop replay") {
                            if playback == nil {
                                started = Date()
                                playback = UUID()
                            } else {
                                playback = nil
                                stage = .stopped
                            }
                        }
                    }
                    Toggle("Keep activity details", isOn: $showDetails).toggleStyle(.checkbox)
                    let activity = ResponseActivity(turn: turn)
                    VStack(alignment: .leading) {
                        ReplyBody(activity: activity, expanded: $expanded) {
                            Text("Reviewing the four supplied distances.").foregroundStyle(.secondary)
                        } answer: {
                            Text(activity.turn.answer).textSelection(.enabled)
                        }
                        if !activity.visible && (stage == .failed || stage == .stopped) {
                            Label(
                                activity.title,
                                systemImage: stage == .failed
                                    ? "exclamationmark.triangle" : "stop.circle"
                            )
                            .foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
                }.padding(ui.layout.padding)
            }
            .task(id: playback) {
                guard let playback else { return }
                for step in [Step.thinking, .search, .read, .calculate, .answer, .complete] {
                    guard self.playback == playback, !Task.isCancelled else { return }
                    stage = step
                    if step != .complete {
                        do { try await Task.sleep(for: .seconds(1.1)) } catch { return }
                    }
                }
                self.playback = nil
            }
            HStack {
                Notice(message: stage == .complete ? "Chart ready" : "Sample chart")
                Spacer()
                Button("Replay chart", systemImage: "arrow.clockwise") { revision += 1 }
            }
            WidgetCard(document: sample).id(revision)
        }

        private var turn: Turn {
            let output = stage == .answer || stage == .complete
            return Turn(
                date: started, question: "Plot my runs", mode: .local, effort: .auto,
                answer: output ? "Your distance increased each week." : "",
                thought: showDetails ? "Reviewing the four supplied distances." : "",
                work: stage.work, firstText: output ? 4.4 : nil, state: stage.state)
        }
        private var sample: WidgetDocument {
            let points = [3.0, 4.2, 5.1, 6.5].enumerated().map { index, value in
                WidgetDatum(id: String(index), label: "Week \(index + 1)", value: value)
            }
            return WidgetDocument(
                title: "Weekly distance", caption: nil,
                items: [
                    WidgetItem(
                        id: "distance", title: nil,
                        content: .chart(points: points, style: "bar", unit: "km")),
                    WidgetItem(
                        id: "goal", title: "Next week’s goal",
                        content: .slider(min: 1, max: 15, step: 0.5, value: 7, unit: "km")),
                ])
        }
    }
#endif
