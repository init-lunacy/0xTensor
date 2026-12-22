#if DEBUG
    import SwiftUI

    struct SamplePreferences: View {
        @Environment(DirectionSession.self) var session
        @Environment(\.directionStyle) var s
        var body: some View {
            VStack(alignment: .leading, spacing: 22) {
                Text("Settings").font(s.font(24, .semibold)).tracking(-0.85)
                HStack(alignment: .top, spacing: 24) {
                    VStack(spacing: 3) {
                        ForEach(DirectionSession.SettingsTab.allCases, id: \.self) { item in
                            LabRow(title: item.rawValue, selected: item == session.tab) {
                                session.tab = item
                            }
                        }
                    }.frame(width: 142)
                    Rectangle().fill(s.line).frame(width: 1)
                    ScrollView {
                        pane.id(session.tab).transition(.identity)
                    }.scrollBounceBehavior(.basedOnSize)
                }
            }.frame(maxWidth: 720).padding(.horizontal, 38).padding(.vertical, 24)
        }

        private var pane: some View {
            @Bindable var session = session
            return VStack(alignment: .leading, spacing: 10) {
                Text(s.instrument ? session.tab.rawValue.uppercased() : session.tab.rawValue)
                    .font(s.font(16, .semibold)).padding(.bottom, 7)
                LabRule()
                switch session.tab {
                case .general:
                    Toggle("Show suggestions", isOn: $session.showSuggestions)
                    LabRule()
                    Toggle("Show recent messages in history", isOn: $session.showPreviews)
                    LabRule()
                    Toggle("Show response statistics", isOn: $session.showStats)
                    LabRule()
                    HStack {
                        Text("Thinking")
                        Spacer()
                        Picker("Thinking", selection: $session.effort) {
                            ForEach(Effort.allCases) { item in Text(item.label).tag(item) }
                        }.labelsHidden().fixedSize()
                    }
                case .appearance:
                    Toggle("Dark appearance", isOn: $session.dark)
                    LabRule()
                    Toggle("Reduce motion", isOn: $session.reduced)
                    LabRule()
                    HStack {
                        Text("Message size")
                        Slider(value: $session.textSize, in: 13...20, step: 1).frame(maxWidth: 160)
                        Text("\(Int(session.textSize)) pt").font(s.meta)
                    }
                    Text("How can I help you today?").font(.system(size: session.textSize)).padding(
                        .vertical, 10)
                    LabRule()
                    Text("Reduce Motion on your Mac takes priority.").font(.caption).foregroundStyle(
                        s.muted)
                case .engine:
                    LabeledContent("Model", value: session.model)
                    LabRule()
                    LabeledContent("Hardware", value: "Apple M4")
                    LabRule()
                    LabeledContent("Activity", value: session.label)
                    LabRule()
                case .activity:
                    Toggle("Show activity at the top", isOn: $session.showActivity)
                    LabRule()
                    Button("Preview a loading sequence") { session.start(.load(session.model)) }
                        .disabled(!session.showActivity || session.job != nil)
                    Button("Preview an error") {
                        session.completion = PresenceActivity(
                            id: UUID(), category: .catalog, outcome: .failed)
                    }.disabled(!session.showActivity || session.job != nil)
                    LabRule()
                    Text("These previews stay inside the gallery. macOS notifications are untouched.")
                        .font(.caption).foregroundStyle(s.muted)
                }
                Text("Changes apply to all previews.").font(.caption).foregroundStyle(s.muted)
                    .padding(.top, 18)
            }.toggleStyle(PreviewSwitch()).controlSize(.small).font(s.font(13))
        }
    }

    private struct PreviewSwitch: ToggleStyle {
        @Environment(\.directionStyle) private var s
        func makeBody(configuration: Configuration) -> some View {
            Button {
                configuration.isOn.toggle()
            } label: {
                HStack(spacing: 10) {
                    configuration.label
                    Spacer(minLength: 10)
                    indicator(on: configuration.isOn)
                        .animation(s.settle, value: configuration.isOn)
                }.frame(minHeight: 22).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityRepresentation {
                    Toggle(isOn: configuration.$isOn) { configuration.label }
                }
        }
        @ViewBuilder private func indicator(on: Bool) -> some View {
            switch s.direction {
            case .precision:
                Capsule().fill(on ? s.ink : s.line).frame(width: 30, height: 17)
                    .overlay { Circle().fill(s.canvas).frame(width: 13).offset(x: on ? 6.5 : -6.5) }
            case .dither:
                ZStack {
                    Capsule().fill(on ? s.accent.opacity(0.25) : s.line)
                    HStack(spacing: 2) {
                        ForEach(0..<6, id: \.self) { i in
                            VStack(spacing: 2) {
                                ForEach(0..<2, id: \.self) { _ in
                                    Rectangle().fill(s.accent).frame(width: 2, height: 2)
                                }
                            }.opacity(on ? 1 : 0)
                                .animation(
                                    s.reduced ? nil : .easeOut(duration: 0.1).delay(Double(i) * 0.026),
                                    value: on)
                        }
                    }
                    Circle().fill(on ? s.accent : s.muted).frame(width: 13).offset(x: on ? 8 : -8)
                }.frame(width: 34, height: 18)
            case .instrument:
                HStack(spacing: 8) {
                    Text(on ? "ON" : "OFF").foregroundStyle(on ? s.accent : s.muted).font(s.meta)
                    Rectangle().fill(s.line).frame(width: 29, height: 16)
                        .overlay {
                            Rectangle().fill(on ? s.accent : s.muted).frame(width: 12, height: 12)
                                .offset(x: on ? 6.5 : -6.5)
                        }
                }
            }
        }
    }
#endif
