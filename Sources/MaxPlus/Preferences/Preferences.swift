import SwiftUI

struct MemoryPanel: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) var store
    @Environment(\.dismiss) var dismiss
    @AppStorage("memory") var enabled = true
    @AppStorage("recall") var recall = false
    @State private var note = ""
    @State private var editing: String?
    var clean: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Label("Memory", systemImage: "brain").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Toggle("Use saved notes", isOn: $enabled).toggleStyle(PrecisionSwitch())
            Toggle("Recall relevant past conversations", isOn: $recall).toggleStyle(PrecisionSwitch()).disabled(!enabled)
            Text(
                "For local chats only. You can also say “Remember that I prefer short replies.” Avoid saving secrets."
            ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Text("Saved notes").bold()
                Spacer()
                Text("\(store.library.notes.count) of 32").foregroundStyle(.secondary)
            }
            if store.library.notes.isEmpty {
                ContentUnavailableView(
                    "No notes yet", systemImage: "note.text",
                    description: Text("Add a preference to personalize local replies."))
            } else {
                ScrollView {
                    VStack {
                        ForEach(store.library.notes, id: \.self) { s in
                            HStack {
                                Text(s).frame(maxWidth: .infinity, alignment: .leading).textSelection(
                                    .enabled)
                                Glyph("pencil", "Edit note", size: 13) {
                                    editing = s
                                    note = s
                                }
                                Glyph("trash", "Remove note", size: 13) {
                                    store.updateNotes(store.library.notes.filter { $0 != s })
                                    if editing == s {
                                        editing = nil
                                        note = ""
                                    }
                                }
                            }.padding(9).tensorSurface(.row, fill: ui.mist)
                        }
                    }
                }
            }
            HStack {
                TextField("A preference or useful detail", text: $note, axis: .vertical).lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)
                if editing != nil {
                    Button("Cancel") {
                        editing = nil
                        note = ""
                    }
                }
                Button(editing == nil ? "Add" : "Save") {
                    var next = store.library.notes
                    if let editing, let i = next.firstIndex(of: editing) {
                        next[i] = clean
                    } else {
                        next.append(clean)
                    }
                    store.updateNotes(next)
                    note = ""
                    editing = nil
                }.buttonStyle(PrimaryAction()).disabled(
                    clean.isEmpty || clean.count > 400 || store.library.notes.contains(clean)
                        || (editing == nil && store.library.notes.count >= 32))
            }
            if clean.count > 400 { Text("Keep this note to 400 characters.").foregroundStyle(.orange) }
        }.padding(20).frame(width: 490, height: 455).background(InterfaceTheme.canvas)
    }
}

struct StatusPanel: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) var store
    @Environment(\.dismiss) var dismiss
    @State private var confirm = false
    @State private var stopTarget: Date?
    var engine: Engine { store.engine }
    var body: some View {
        VStack(alignment: .leading, spacing: ui.layout.section) {
            HStack {
                EngineBloom(state: EngineBloomState(engine.status, thinking: store.presence.waitingForReply), size: 42)
                VStack(alignment: .leading) {
                    Text("Engine status").font(.title2.weight(.semibold))
                    HStack {
                        EngineDot(state: engine.status.state)
                        Text(engine.label).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            SettingsList(margin:2) {
                let status = store.engineStatus
                InspectorSection(status.model) {
                    LabeledContent("Provider", value: status.provider)
                    LabeledContent("Engine", value: status.profile.engineLabel)
                    LabeledContent("Connection", value: status.connection)
                    if let context = status.context { LabeledContent("Context", value: context) }
                    if let cache = status.cache { LabeledContent("Cache", value: cache) }
                    if let memory = status.memory { LabeledContent("Working memory", value: memory) }
                    if let peak = status.peak { LabeledContent("Peak memory", value: peak) }
                    if let limit = status.budget { LabeledContent("Engine budget", value: limit) }
                    if let stats = status.stats {
                        LabeledContent("Memory pressure", value: stats.memory_pressure.capitalized)
                        LabeledContent("Thermal state", value: stats.thermal_state.capitalized)
                        if let rate = status.decode {
                            LabeledContent("Decode rate", value: rate)
                        }
                        if let fraction = stats.metrics.draft_acceptance_rate {
                            LabeledContent(
                                "Draft acceptance", value: String(format: "%.1f%%", fraction * 100))
                        }
                    }
                }
                InspectorSection("Recent events") {
                    ForEach(engine.activity.indices.prefix(4), id: \.self) { i in
                        Text(engine.activity[i]).font(.callout.monospacedDigit())
                    }
                    if let policy = status.releasePolicy {
                        Text(policy).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            HStack {
                Button("Copy diagnostics") { store.copy(engine.diagnostics) }.help(
                    "Excludes prompts, answers and file paths")
                Button("Web app") { engine.openWeb() }.disabled(!engine.online)
                Spacer()
                if engine.online || engine.loading {
                    Button(engine.owns ? "Stop engine…" : "Disconnect") {
                        stopTarget = engine.started
                        if engine.owns { confirm = true } else { disconnect() }
                    }.disabled(!store.canChangeEngine)
                } else {
                    Button(store.recoveryIssue == nil ? "Connect" : "Retry restoration") {
                        Task { await store.connectEngine() }
                    }.disabled(!store.canChangeEngine).buttonStyle(PrimaryAction())
                }
            }
        }.padding(20).frame(width: 490, height: 570).background(InterfaceTheme.canvas)
            .alert("Stop the local engine?", isPresented: $confirm) {
                Button("Cancel", role: .cancel) {}
                Button("Stop engine", role: .destructive) { disconnect() }
            } message: {
                Text("This also stops the web app served by this instance.")
            }
    }
    private func disconnect() {
        guard let stopTarget else { return }
        Task {
            do { try await store.disconnectEngine(started: stopTarget) }
            catch { store.banner = error.localizedDescription }
        }
    }
}
