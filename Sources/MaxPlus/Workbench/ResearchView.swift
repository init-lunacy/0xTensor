import SwiftUI

struct ResearchView: View {
    @Environment(Workspace.self) private var store
    @State var desk = ResearchController()
    @State private var confirmSharing = false
    @State private var confirmRemoval = false
    let configure: () -> Void
    let legacy: () -> Void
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
            Button("Share locally") { desk.share(studio) }
        } message: {
            Text(
                "Local clients can read the model ID, chip, available settings, priorities, pilot measurements and overall verdict. No chats, paths, questions or answers are included. This replaces any previously shared summary."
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
        VStack(alignment: .leading, spacing: 10) {
            Label("Connect an agent", systemImage: "point.3.connected.trianglepath.dotted").font(
                .headline
            ).foregroundStyle(Color.iris)
            Text(
                "Add the copied server to an MCP client. The client starts a local helper on demand. Agents can explore policies offline and leave ideas for review."
            )
            .font(.callout)
            HStack {
                Button("Copy MCP configuration", systemImage: "doc.on.doc") { desk.copyConfiguration() }
                    .buttonStyle(.borderedProminent).tint(Color.iris)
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
                LinearGradient(
                    colors: [Color.iris.opacity(0.11), .cyan.opacity(0.06)], startPoint: .topLeading,
                    endPoint: .bottomTrailing), in: .rect(cornerRadius: 16))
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
            }.padding(12)
            if desk.inbox.isEmpty {
                SettingDivider()
                Text("New proposals appear here. Try studio_guide in your connected client.").font(
                    .callout
                ).foregroundStyle(.secondary).padding(12)
            }
            ForEach(desk.inbox) { proposal in
                SettingDivider()
                Button {
                    desk.open(proposal)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: icon(proposal.kind)).foregroundStyle(Color.iris).frame(
                            width: 22)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: proposal.title).fontWeight(.medium).lineLimit(2)
                            Text("\(proposal.kind.label) · \(proposal.id.prefix(10))").foregroundStyle(
                                .secondary
                            ).font(.caption)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }.padding(12).contentShape(Rectangle())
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
                Button("Share current…") { confirmSharing = true }.disabled(
                    studio.current?.finished != true || studio.report == nil)
            }.padding(12)
        }
    }
    private var files: some View {
        DisclosureGroup("Classic plan exchange") {
            HStack {
                Button("Export plan…") { store.lab.exportPlan(false) }
                Button("Measurements…") { store.lab.exportPlan(true) }.disabled(store.lab.report == nil)
                Button("Load plan…") { legacy() }
            }.padding(.vertical, 8)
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
            VStack(alignment: .leading, spacing: 8) {
                Label(p.kind.label, systemImage: icon(p.kind)).foregroundStyle(Color.iris)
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
                    Text(verbatim: formula).font(.body.monospaced()).textSelection(.enabled).padding(12)
                }
            }
            if let recipe = p.recipe {
                SettingsGroup(
                    "New projection mix",
                    note:
                        "A live run builds a separate checkpoint. Structural checks cannot predict model quality."
                ) {
                    Text(recipe.label).padding(12)
                }
            }
            if p.kind == .idea {
                Text("This idea needs a reviewed implementation. Studio cannot run submitted code.")
                    .foregroundStyle(.secondary)
            } else {
                SettingsGroup(
                    "Local verification",
                    note:
                        "Loading keeps your current model, budget and priorities. Automatic search and protected validation will be enabled."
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
                        }.padding(12).monospacedDigit()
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
                                Button("Review in Autopilot") { if desk.stage(in: studio) { configure() } }
                                    .disabled(desk.checked?.id != p.id).buttonStyle(.borderedProminent).tint(
                                        Color.iris)
                            }
                        }
                    }.padding(12)
                }
            }
        }
    }
}
