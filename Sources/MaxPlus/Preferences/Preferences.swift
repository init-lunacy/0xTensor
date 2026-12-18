import SwiftUI

struct MemoryPanel: View {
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
            Toggle("Use saved notes", isOn: $enabled)
            Toggle("Recall relevant past conversations", isOn: $recall).disabled(!enabled)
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
                            }.padding(9).background(Color.mist, in: .rect(cornerRadius: 10))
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
                }.buttonStyle(.borderedProminent).disabled(
                    clean.isEmpty || clean.count > 400 || store.library.notes.contains(clean)
                        || (editing == nil && store.library.notes.count >= 32))
            }
            if clean.count > 400 { Text("Keep this note to 400 characters.").foregroundStyle(.orange) }
        }.padding(24).frame(width: 490, height: 455)
    }
}

struct StatusPanel: View {
    @Environment(Workspace.self) var store
    @Environment(\.dismiss) var dismiss
    @State private var confirm = false
    var engine: Engine { store.engine }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Bloom(size: 36)
                VStack(alignment: .leading) {
                    Text("Engine status").font(.title2.weight(.semibold))
                    HStack {
                        EngineDot(engine: engine)
                        Text(engine.label).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Form {
                Section("Swift Qwen4 · " + engine.profile.label) {
                    LabeledContent(
                        "Engine", value: engine.profile.engineLabel)
                    LabeledContent(
                        "Connection",
                        value: engine.owns
                            ? "Managed by this app"
                            : engine.online ? "Existing web server" : "Local only")
                    LabeledContent(
                        "Context",
                        value: engine.profile.compactKV
                            ? "64K · NVFP4 KV · BF16 state" : "64K · INT8 KV · BF16 state")
                    if let stats = engine.stats {
                        LabeledContent(
                            "Working memory",
                            value: String(
                                format: "%.2f GiB · 22 GiB budget",
                                stats.memory_actual.current_bytes / 1_073_741_824))
                        LabeledContent(
                            "Peak memory",
                            value: String(
                                format: "%.2f GiB", stats.memory_actual.peak_bytes / 1_073_741_824))
                        LabeledContent("Memory pressure", value: stats.memory_pressure.capitalized)
                        LabeledContent("Thermal state", value: stats.thermal_state.capitalized)
                        if let rate = stats.metrics.decode_tokens_per_second {
                            LabeledContent("Session decode", value: String(format: "%.1f tok/s", rate))
                        }
                        if let fraction = stats.metrics.draft_acceptance_rate {
                            LabeledContent(
                                "Draft acceptance", value: String(format: "%.1f%%", fraction * 100))
                        }
                    }
                }
                Section("Recent events") {
                    ForEach(engine.activity.indices.prefix(4), id: \.self) { i in
                        Text(engine.activity[i]).font(.callout.monospacedDigit())
                    }
                    Text(
                        "The engine releases idle weights after 10 minutes and reloads when you send a message."
                    ).font(.caption).foregroundStyle(.secondary)
                }
            }.formStyle(.grouped)
            HStack {
                Button("Copy diagnostics") { store.copy(engine.diagnostics) }.help(
                    "Excludes prompts, answers and file paths")
                Button("Web app") { engine.openWeb() }.disabled(!engine.online)
                Spacer()
                if engine.online || engine.loading {
                    Button(engine.owns ? "Stop engine…" : "Disconnect") {
                        if engine.owns { confirm = true } else { engine.stop() }
                    }.disabled(store.busy || store.lab.running)
                } else {
                    Button("Connect") { engine.start() }.disabled(store.lab.running).buttonStyle(
                        .borderedProminent)
                }
            }
        }.padding(22).frame(width: 490, height: 570)
            .alert("Stop the local engine?", isPresented: $confirm) {
                Button("Cancel", role: .cancel) {}
                Button("Stop engine", role: .destructive) { engine.stop() }
            } message: {
                Text("This also stops the web app served by this instance.")
            }
    }
}
