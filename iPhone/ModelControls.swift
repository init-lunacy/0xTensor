import SwiftUI

struct ModelChip: View {
    let session: Companion
    @Environment(\.phoneUI) private var ui
    @State private var open = false
    var compact = false
    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 6) {
                if session.switching { ActivityInk(motif: .loading, width: 28) }
                else { Bloom(size: compact ? 15 : 18) }
                Text(session.switching ? "Switching…" : session.modelName)
                    .font(compact ? .footnote.weight(.semibold) : .subheadline.weight(.semibold))
                    .lineLimit(1).truncationMode(.middle)
                    .contentTransition(.opacity)
                Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(open && !ui.reduced ? 180 : 0))
            }
            .animation(ui.motion, value: open)
            .animation(ui.motion, value: session.switching)
            .animation(ui.motion, value: session.modelName)
            .padding(.horizontal, 11).padding(.vertical, 8)
            .background(ui.accent.opacity(0.07), in: .capsule).frame(minHeight: 44)
        }.buttonStyle(TouchFeedback())
            .disabled(session.phase != .online)
            .accessibilityLabel("Model, " + session.modelName)
            .sheet(isPresented: $open) { ModelControls(session: session) }
            .onChange(of: session.phase) { _, phase in if phase != .online { open = false } }
            #if DEBUG && targetEnvironment(simulator)
            .task {
                if compact && CommandLine.arguments.contains("--controls") {
                    try? await Task.sleep(for: .milliseconds(300))
                    open = true
                }
            }
            #endif
    }
}

struct ModelControls: View {
    let session: Companion
    @Environment(PhonePreferences.self) private var preferences
    @Environment(\.phoneUI) private var ui
    @Environment(\.dismiss) private var dismiss
    @State private var pending: PhoneModel?
    @State private var confirmation = 0
    @Namespace private var effortMarker
    private var requested: PhoneModel? { controls?.models.first { $0.id == session.requestedModel } }
    private var status: String {
        if session.switching { return "Verifying on Mac" }
        return controls?.current == nil ? "Connected to Mac" : "Active on Mac"
    }
    private var controls: PhoneControls? { session.controls }
    private var alternatives: [PhoneModel] {
        (controls?.models ?? []).filter { $0.id != controls?.current?.id }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        VStack(alignment: .leading, spacing: 7) {
                            Label(status, systemImage: "macbook").contentTransition(.opacity)
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Text(verbatim: requested?.name ?? session.modelName).font(.title2.weight(.semibold))
                                .tracking(-0.7).lineLimit(3).contentTransition(.opacity)
                            if session.switching { ActivityInk(motif: .loading) }
                        }
                        Spacer()
                        ModelBloom(switching: session.switching, confirmation: confirmation,
                                   ink: ui.accent, reduced: ui.reduced, motion: ui.motion).frame(width: 96, height: 96)
                    }.padding(.leading, 18).padding(.trailing, 9).padding(.vertical, 9)
                        .background(ui.accent.opacity(0.06), in: .rect(cornerRadius: ui.radius))
                        .animation(ui.motion, value: session.switching)
                        .animation(ui.motion, value: session.modelName)
                    if !alternatives.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(alternatives) { model in
                                Button { pending = model } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "cpu")
                                        Text(verbatim: model.name).lineLimit(2).multilineTextAlignment(.leading)
                                        Spacer()
                                        if model.id == session.requestedModel {
                                            Text("Loading").font(.caption.weight(.medium))
                                        } else {
                                            Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.secondary)
                                        }
                                    }.padding(.horizontal, 14).frame(minHeight: 54).contentShape(Rectangle())
                                }.buttonStyle(TouchFeedback())
                                    .disabled(controls?.canSwitch != true || session.switching || session.sending)
                                if model.id != alternatives.last?.id { Divider().padding(.leading, 44) }
                            }
                        }.phoneSurface(ui)
                    }
                    Text(alternatives.isEmpty
                         ? "To allow another installed model, open Settings → iPhone → Model access on the Mac."
                         : "A switch changes both devices. The Mac must be idle and will test the model before using it.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let problem = controls?.problem ?? session.issue { Text(problem).font(.footnote).foregroundStyle(.red) }
                    Text("Thinking effort").font(.headline).accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(PhoneChoices.Effort.allCases, id: \.self) { level in
                            Button { withAnimation(ui.motion) { preferences.values.effort = level } } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: level.symbol).frame(width: 22)
                                    Text(level.title).font(.body)
                                    Spacer()
                                    if level == session.effort {
                                        Image(systemName: "checkmark").fontWeight(.semibold)
                                            .matchedGeometryEffect(id: "check", in: effortMarker)
                                    }
                                }.padding(.horizontal, 14).frame(minHeight: 47)
                                    .background {
                                        if level == session.effort {
                                            Rectangle().fill(ui.accent.opacity(0.075))
                                                .matchedGeometryEffect(id: "selection", in: effortMarker)
                                        }
                                    }
                                    .contentShape(Rectangle())
                            }.buttonStyle(TouchFeedback()).disabled(!session.allowsEffort)
                                .accessibilityAddTraits(level == session.effort ? .isSelected : [])
                            if level != .xhigh { Divider().padding(.leading, 46) }
                        }
                    }.clipShape(.rect(cornerRadius: ui.radius)).phoneSurface(ui)
                    Text(session.allowsEffort ? "Applies to your next message. Higher effort can take longer." :
                         "Your Mac has locked thinking to Auto.").font(.footnote).foregroundStyle(.secondary)
                }.padding(ui.inset)
            }.background(ui.paper).navigationTitle("Model & thinking").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.fontWeight(.semibold) }
            .confirmationDialog("Switch the model on both devices?", isPresented: Binding(
                get: { pending != nil }, set: { if !$0 { pending = nil } }
            ), presenting: pending) { model in
                Button("Use " + model.name) { session.pick(model) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("Your Mac will unload the current model. You can keep reading while the new model loads.") }
        }.presentationDragIndicator(.visible)
            .onChange(of: controls?.current?.id) { old, new in
                if old != nil, new != nil, !session.switching { confirmation += 1 }
            }
            .sensoryFeedback(.success, trigger: confirmation) { _, _ in ui.choices.haptics }
            #if DEBUG && targetEnvironment(simulator)
            .task {
                if CommandLine.arguments.contains("--switch-demo"), let model = alternatives.first {
                    try? await Task.sleep(for: .seconds(1))
                    session.pick(model)
                    try? await Task.sleep(for: .seconds(1))
                    withAnimation(ui.motion) { preferences.values.effort = .high }
                }
            }
            #endif
    }
}

extension PhoneChoices.Effort {
    var symbol: String {
        switch self {
        case .auto: "sparkles"
        case .none: "bolt"
        case .low: "circle.bottomhalf.filled"
        case .high: "circle.lefthalf.filled"
        case .xhigh: "circle.inset.filled"
        }
    }
}

struct EffortChip: View {
    @Environment(\.phoneUI) private var ui
    let session: Companion
    @Environment(PhonePreferences.self) private var preferences
    var body: some View {
        @Bindable var preferences = preferences
        Menu {
            Picker("Thinking effort", selection: $preferences.values.effort) {
                ForEach(PhoneChoices.Effort.allCases, id: \.self) { level in
                    Label(level.title, systemImage: level.symbol).tag(level)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: session.allowsEffort ? "brain" : "lock")
                Text(session.effort.title).lineLimit(1).contentTransition(.opacity)
                    .animation(ui.motion, value: session.effort)
            }.font(.footnote.weight(.medium)).frame(minHeight: 44)
        }.disabled(!session.allowsEffort).accessibilityLabel("Thinking effort, " + session.effort.title)
    }
}
