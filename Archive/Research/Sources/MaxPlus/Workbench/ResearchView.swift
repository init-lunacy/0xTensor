import SwiftUI

struct ResearchView: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    @State var desk = ResearchController()
    @State private var confirmSharing = false
    @State private var confirmRemoval = false
    let configure: () -> Void
    let legacy: () -> Void
    var tune: ((TuneIntent) -> Void)?
    private var studio: StudioController { store.lab.studio }

    var body: some View {
        SettingsList {
            if let proposal = desk.selected {
                detail(proposal)
            } else {
                connection
                inbox
                if !store.engine.standalone {
                    sharing
                    files
                }
            }
            if let message = desk.message, !message.hasPrefix("Copied") {
                Text(message).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .task {
            desk.refresh()
            if !store.engine.standalone { await studio.refresh() }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                if !desk.busy { desk.refresh() }
            }
        }
        .onDisappear { desk.stop() }
        .alert("Share this experiment summary?", isPresented: $confirmSharing) {
            Button("Cancel", role: .cancel) {}
            Button("Share locally") { desk.sharePreview() }
        } message: {
            Text(
                "Local clients can read the model category, chip, available settings, priorities, pilot measurements and overall verdict. No chats, paths, questions or answers are included. This replaces any previously shared summary."
            )
        }
        .alert("Remove this proposal?", isPresented: $confirmRemoval) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { if let p = desk.selected { desk.dismiss(p) } }
        } message: {
            Text("Recorded experiments and proposals already loaded in Autopilot are preserved.")
        }
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: ui.layout.gap) {
            Label("Connect an agent", systemImage: "point.3.connected.trianglepath.dotted").font(
                .headline
            ).foregroundStyle(ui.accent)
            Text(
                "Add the copied server to an MCP client. The client starts a local helper on demand. Agents can explore policies offline and leave ideas for review."
            )
            .font(.callout)
            HStack {
                Button("Copy MCP configuration", systemImage: "doc.on.doc") { desk.copyConfiguration() }
                    .buttonStyle(PrimaryAction()).tint(ui.accent)
                Button("Open guide") {
                    if let url = Bundle.main.url(forResource: "AgentGuide", withExtension: "md") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            if let message = desk.message, message.hasPrefix("Copied") {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(15)
            .background(
                InterfaceTheme.rail, in: .rect(cornerRadius: ui.corner(.surface)))
    }
    private var inbox: some View {
        SettingsGroup(
            "Research inbox",
            note:
                "Proposals are untrusted. Only you can start a live experiment or apply a validated profile."
        ) {
            HStack {
                Text("\(desk.inbox.count) pending").foregroundStyle(.secondary)
                Spacer()
                Button("Import JSON…") { desk.importProposal() }
                Button("Refresh", systemImage: "arrow.clockwise") { desk.refresh() }.labelStyle(
                    .iconOnly)
            }.padding(ui.layout.inset)
            if desk.inbox.isEmpty {
                SettingDivider()
                Text("New proposals appear here. Try studio_guide in your connected client.").font(
                    .callout
                ).foregroundStyle(.secondary).padding(ui.layout.inset)
            }
            ForEach(desk.inbox) { proposal in
                SettingDivider()
                Button {
                    desk.open(proposal)
                } label: {
                    HStack(spacing: ui.layout.inset) {
                        Image(systemName: icon(proposal.kind)).foregroundStyle(ui.accent).frame(
                            width: 22)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: proposal.title).fontWeight(.medium).lineLimit(2)
                            Text("\(proposal.kind.label) · \(proposal.id.prefix(10))").foregroundStyle(
                                .secondary
                            ).font(.caption)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }.padding(ui.layout.inset).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
    private var sharing: some View {
        SettingsGroup(
            "Experiment context",
            note:
                "Optional. Open a completed experiment in Autopilot to choose what to share. Stopping sharing cannot recall copies already read."
        ) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(desk.shared == nil ? "Private" : "One summary shared")
                    if let item = desk.shared {
                        Text("\(item.chip) · \(item.pilots.count) pilots").font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if desk.shared != nil { Button("Stop sharing") { desk.unshare() } }
                Button("Preview current…") { desk.previewShare(studio) }.disabled(
                    studio.current?.finished != true || studio.report == nil)
            }.padding(ui.layout.inset)
            if let preview = desk.preview {
                SettingDivider()
                Text(verbatim: preview).font(.caption.monospaced()).textSelection(.enabled)
                    .padding(ui.layout.inset)
                Button("Share this exact summary…") { confirmSharing = true }.padding(ui.layout.inset)
            }
        }
    }
    private var files: some View {
        DisclosureGroup("Classic plan exchange") {
            HStack {
                Button("Export plan…") { store.lab.exportPlan(false) }
                Button("Measurements…") { store.lab.exportPlan(true) }.disabled(store.lab.report == nil)
                Button("Load plan…") { legacy() }
            }.padding(.vertical, ui.layout.small)
        }
    }
    private func icon(_ kind: ResearchProposal.Kind) -> String {
        switch kind {
        case .idea: "lightbulb"
        case .policy: "function"
        case .recipe: "square.stack.3d.up"
        }
    }
    private func detail(_ p: ResearchProposal) -> some View {
        Group {
            HStack {
                Button("Inbox", systemImage: "chevron.left") { desk.open(nil) }.disabled(desk.busy)
                Spacer()
                Button("Remove…", role: .destructive) { confirmRemoval = true }.disabled(desk.busy)
            }
            VStack(alignment: .leading, spacing: ui.layout.small) {
                Label(p.kind.label, systemImage: icon(p.kind)).foregroundStyle(ui.accent)
                Text(verbatim: p.title).font(.title2.weight(.semibold))
                Text(verbatim: p.hypothesis).textSelection(.enabled)
                Text(verbatim: p.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                    .textSelection(.enabled)
                if let parent = p.parent { Text("Based on \(parent.prefix(12))").font(.caption) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let formula = p.formula {
                SettingsGroup(
                    "Priority adjustment",
                    note:
                        "This expression can change which pilot runs next. The protected score and validation rules stay fixed."
                ) {
                    Text(verbatim: formula).font(.body.monospaced()).textSelection(.enabled).padding(ui.layout.inset)
                }
            }
            if let recipe = p.recipe {
                SettingsGroup(
                    "New projection mix",
                    note:
                        "Requires explicitly enabled weight builds. A live run writes a separate checkpoint and retains the source. Disk use and build time count toward the experiment cost. Structural checks cannot predict quality. The proposal ID below identifies its provenance."
                ) {
                    Text(recipe.label).padding(ui.layout.inset)
                }
            }
            if p.kind == .idea {
                if let tune, let run = studio.current, let question = p.parent,
                   desk.shared?.routingQuestions?.values.contains(question) == true {
                    Button("Review routing experiment…") {
                        do { tune(try TuneResearch.review(p, original: run, shared: desk.shared)) }
                        catch { desk.message = error.localizedDescription }
                    }.disabled(store.lab.running)
                    Text("Only the named routing test can run. Existing limits and validation stay in force.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Ideas are for review. New capabilities require a reviewed adapter change.")
                        .foregroundStyle(.secondary)
                }
            } else {
                SettingsGroup(
                    "Local verification",
                    note:
                        "Review uses your current model, budget and priorities. Automatic search and protected validation must already be enabled. Policies are checked on held-out simulations first; live comparisons must include setup at equal budgets."
                ) {
                    if let check = desk.checked {
                        VStack(alignment: .leading, spacing: 9) {
                            if let c = check.comparison {
                                LabeledContent(
                                    "Retained gain · \(c.cases) simulations",
                                    value: String(format: "%.2f%% → %.2f%%", c.baseline, c.proposed))
                                LabeledContent(
                                    "Better · worse · tied",
                                    value: "\(c.better) · \(c.worse) · \(c.cases-c.better-c.worse)")
                                LabeledContent(
                                    "Simulated time change",
                                    value: String(format: "%+.2f%%", c.costPercent))
                                if c.proposed <= c.baseline {
                                    Text("No overall simulated gain.").foregroundStyle(.orange)
                                }
                            }
                            Text(check.summary).font(.caption).foregroundStyle(.secondary)
                        }.padding(ui.layout.inset).monospacedDigit()
                        SettingDivider()
                    }
                    HStack {
                        if desk.busy {
                            ProgressView().controlSize(.small)
                            Text("Checking…")
                            Spacer()
                            Button("Stop") { desk.stop() }
                        } else {
                            Button(desk.checked == nil ? "Check proposal" : "Check again") {
                                desk.check(p)
                            }
                            Spacer()
                            if !store.engine.standalone {
                                Button("Review in Autopilot") {
                                    Task {
                                        if await desk.stage(in: studio, goals: store.lab.plan, root: store.engine.root) { configure() }
                                    }
                                }
                                    .disabled(desk.checked?.id != p.id).buttonStyle(PrimaryAction()).tint(
                                        ui.accent)
                            }
                        }
                    }.padding(ui.layout.inset)
                }
            }
        }
    }
}
