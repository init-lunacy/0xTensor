import MarkdownUI
import SwiftUI

struct ModelBrowser: View {
    @Environment(\.tensorTheme) private var ui
    enum Page: String, CaseIterable {
        case discover = "Discover"
        case library = "Library"
        case transfers = "Downloads"
    }
    @Environment(Workspace.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var page: Page

    init(page:Page = .discover) { _page = State(initialValue:page) }
    @State private var browser = ModelDiscovery()
    @State private var account = false
    @AppStorage("hub.connected") private var connected = false
    @State private var review: ModelPackage?
    @State private var discard: ModelPackage?
    @State private var removal: LibraryRemoval?
    @State private var confirmStarter = false
    private struct SwitchRequest {
        let source: StudioSource
        let choice: EngineChoice
        let recovery: Bool
    }
    @State private var start: SwitchRequest?
    @State private var comparison = [ModelPackage]()
    @State private var searchID = UUID()
    @State private var more = false
    private var catalog: ModelCatalog { store.catalog }

    private var content: some View {
        VStack(spacing: 0) {
            HStack(spacing: ui.layout.inset) {
                PrecisionMark(size:16, active: catalog.busy)
                Text("Models").font(ui.type.modelTitle).tracking(-0.4)
                Spacer()
                Picker("Section", selection: $page) {
                    ForEach(Page.allCases, id: \.self) { Text($0.rawValue) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 300)
                Spacer()
                Button("Hugging Face account", systemImage: connected ? "person.crop.circle.badge.checkmark" : "person.crop.circle") { account.toggle() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.title3).help("Hugging Face account")
                    .disabled(catalog.downloading)
                    .popover(isPresented: $account) {
                        HubAccount {
                            comparison.removeAll()
                            if page == .discover { search() }
                            else { browser = ModelDiscovery() }
                        }
                    }
                Button(store.setup.offline ? "Back to setup" : "Done") {
                    if store.setup.offline { store.setup.offline = false }
                    else { dismiss() }
                }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 20).frame(height: 54)
            Divider()
            Group {
                switch page {
                case .discover: discover
                case .library: library
                case .transfers: downloads
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.identity)
            if let issue = catalog.issue {
                HStack {
                    Label(issue, systemImage: "exclamationmark.triangle").textSelection(.enabled)
                    Spacer()
                    Button("Dismiss") { catalog.issue = nil }
                }.padding(ui.layout.padding).background(.orange.opacity(0.08))
            }
            if catalog.busy && catalog.pending == nil || (catalog.pending != nil && page != .transfers) {
                HStack {
                    if catalog.downloading, let pending = catalog.pending, pending.bytes > 0 {
                        MatrixMark(.download, scale: .compact, value: Double(catalog.progress) / Double(pending.bytes))
                    } else { PrecisionMark(size:16, active: catalog.busy) }
                    Text(store.setup.running ? store.setup.event?.message ?? catalog.status : catalog.status).lineLimit(1)
                    Spacer()
                    if let pending = catalog.pending {
                        ProgressView(value: Double(catalog.progress), total: Double(pending.bytes))
                            .frame(width: 118)
                        Button("Downloads") { page = .transfers }
                    }
                }.padding(ui.layout.padding).background(.bar)
            }
        }
        .frame(
            minWidth: 830, idealWidth: 960, maxWidth: 1250, minHeight: 570, idealHeight: 670,
            maxHeight: 850
        )
        .background(InterfaceTheme.canvas).tint(ui.accent)
    }

    private var browsing: some View {
        content
        .task { if !store.locked { await catalog.refreshImports() } }
        .onChange(of: store.locked) { _, locked in if locked { dismiss() } }
        .onAppear { if catalog.pending != nil { page = .transfers } }
        .task(id: page) { if page == .transfers { await catalog.refreshTransfer() } }
        .task(id: searchID) {
            if page == .discover { await browser.search(catalog, more: more) }
        }
        .onChange(of: page) { _, next in
            if next == .discover && browser.results.isEmpty && !browser.loading { search() }
            if next == .library { Task { await catalog.refreshImports() } }
        }
        .task(id: browser.selection?.id) { if page == .discover { await browser.inspect(catalog) } }
        .task(id: browser.fitsOnly) { await browser.inspectFits() }
        .onChange(of: catalog.downloading) { old, new in
            if old && !new && catalog.pending == nil {
                page = .library
                Task { await catalog.refreshImports() }
            }
        }
    }

    var body: some View {
        browsing
        .confirmationDialog(
            "Install this model?",
            isPresented: Binding<Bool>(get: { self.review != nil }, set: { if !$0 { self.review = nil } }),
            presenting: review
        ) { package in
            Button("Download \(package.bytes.diskLabel)") {
                page = .transfers
                catalog.download(package, in: store)
            }
        } message: { package in
            Text(
                "\(package.model.id) · \(package.name)\n\(package.files.count) \(package.files.count == 1 ? "file" : "files") · \(ModelFit.requiredSpace(package, coreNeeded: !LocalInstallation.hasCore && !LocalInstallation.hasFull).diskLabel) free space recommended.\n\(browser.fit(package).reason)\n\(coreNotice)\(package.format == .nativeMLX ? "Includes the optional verified MLX-LM provider download if needed. " : "")Review the publisher’s license before continuing. Only download weights you trust."
            )
        }
        .alert("Install Max Plus and Swift Imprint?", isPresented: $confirmStarter) {
            Button("Cancel", role: .cancel) {}
            Button("Download 29 GB") { store.setup.addStarterPair(store) }
        } message: {
            Text(
                "Allow 48 GB of free APFS space. Max Plus includes edits that can reduce refusals. Your existing models will stay available."
            )
        }
        .alert("Move this local copy to Trash?", isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }), presenting: removal
        ) { request in
            Button("Move to Trash", role: .destructive) { catalog.moveToTrash(request, in: store) }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text("\(request.package.model.id) · \(request.package.name)\n\(request.package.bytes.diskLabel) of model data. The original files and chats stay in place. Space may remain in use until you empty the Trash.")
        }
        .alert("Discard download?", isPresented: Binding(
            get: { discard != nil }, set: { if !$0 { discard = nil } }), presenting: discard
        ) { package in
            Button("Discard", role: .destructive) { catalog.discard(package) }
            Button("Cancel", role: .cancel) {}
        } message: { package in
            Text("\(package.model.id) · \(package.name)\nThis clears only the staged download. Installed models and original files stay on your Mac.")
        }
        .confirmationDialog(
            start?.recovery == true ? "Replace the unavailable selection?" : "Test and switch?",
            isPresented: Binding<Bool>(get: { self.start != nil }, set: { if !$0 { self.start = nil } }),
            presenting: start
        ) { request in
            Button(request.recovery ? "Verify and replace" : "Test and use") {
                catalog.testAndUse(request.source, in: store, backend: request.choice.backend, recovery: request.recovery)
            }
        } message: { request in
            let name = catalog.receipts.first { $0.id == request.source.id }?.package.model.id
                ?? request.source.asset?.family ?? request.source.weights.displayName
            let detail = request.recovery
                ? "Keep a backup of the old selection. Replace it only after a local reply succeeds."
                : "This changes the default on this Mac and its paired iPhone after a local reply succeeds."
            Text("\(name) · \(request.choice.backend.label)\n\(request.choice.limits)\n\(detail)")
        }
    }

    private var coreNotice: String {
        store.engine.standalone && !LocalInstallation.hasFull && !LocalInstallation.hasCore
            ? "First use also downloads 156 MB of browser tools. Allow 4 GB for setup. " : ""
    }
    private func search(more: Bool = false) {
        self.more = more
        searchID = UUID()
    }

    @FocusState private var searching: Bool
    private var discover: some View {
        @Bindable var browser = browser
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: ui.layout.inset) {
                SearchRow(focused: searching, style: .library) {
                    TextField("Search or paste owner/model", text: $browser.query).focused($searching)
                        .onSubmit { search() }
                    Button("Search", systemImage: "arrow.right.circle.fill") { search() }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(ui.accent)
                }
                HStack {
                    Picker("Order", selection: $browser.sort) {
                        ForEach(ModelDiscovery.Sort.allCases, id: \.self) { Text($0.rawValue) }
                    }.labelsHidden().onChange(of: browser.sort) { search() }
                    Spacer()
                    Toggle("Fits my Mac", isOn: $browser.fitsOnly).toggleStyle(.button).controlSize(
                        .small)
                }
                if browser.loading || browser.fitting {
                    HStack {
                        MatrixMark(browser.fitting ? .tool : .search)
                        Text(browser.fitting ? "Checking variants…" : "Searching Hugging Face…")
                    }
                        .controlSize(.small)
                }
                if let message = browser.problem {
                    RecoveryView(motif: .interrupted, title: "Search interrupted", detail: message) {
                        Button("Try again") { search() }
                    }
                }
                ScrollView {
                    LazyVStack(spacing: 5) {
                        if browser.visible.isEmpty && !browser.loading && !browser.fitting
                            && browser.problem == nil
                        {
                            RecoveryView(motif: .search, title: browser.fitsOnly ? "No estimated fits" : "No matches",
                                         detail: browser.fitsOnly ? "Review all variants and their limits." : "Try a publisher or a model name.") {
                                if browser.fitsOnly {
                                    Button("Show all results") { browser.fitsOnly = false }
                                } else {
                                    Button("Clear search") { browser.query = ""; searching = true; search() }
                                }
                            }
                        }
                        ForEach(browser.visible) { model in
                            Button {
                                browser.selection = model
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(
                                        model.id.split(separator: "/").last.map(String.init) ?? model.id
                                    )
                                    .font(.body.weight(.semibold)).lineLimit(2).truncationMode(.middle)
                                    HStack {
                                        Text(model.id.split(separator: "/").first.map(String.init) ?? "")
                                        Spacer()
                                        if model.gated { Image(systemName: "lock") }
                                        Label(
                                            model.downloads.formatted(.number.notation(.compactName)),
                                            systemImage: "arrow.down")
                                    }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }.padding(11).frame(maxWidth: .infinity, alignment: .leading)
                                    .railSelection(model.id == browser.selection?.id)
                            }.buttonStyle(SoftButton(.tile))
                        }
                        if browser.results.count == browser.limit && browser.limit < 100 {
                            Button("Show more") { search(more: true) }.disabled(
                                browser.loading || browser.fitting)
                        }
                    }
                }
            }.padding(ui.layout.padding).frame(width: 292).background(RailSurface())
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    hardware
                    if !comparison.isEmpty { compare }
                    if let selected = browser.selection {
                        if let detail = browser.details[selected.id] {
                            ModelDetail(
                                detail: detail, discovery: browser,
                                canInstall: !catalog.busy && catalog.pending == nil
                                    && !store.setup.running,
                                compare: $comparison, connect: { account = true }, install: { review = $0 }
                            ).id(selected.id)
                        } else if let issue = browser.detailProblem {
                            Text(issue).foregroundStyle(.secondary)
                            HStack {
                                Button("Retry") { Task { await browser.inspect(catalog) } }
                                Button("Hugging Face account") { account = true }.buttonStyle(.link)
                            }
                        } else {
                            HStack { MatrixMark(.reading); Text("Inspecting files…") }
                        }
                    } else {
                        ContentUnavailableView(
                            "Browse Hugging Face", systemImage: "square.stack.3d.up",
                            description: Text(
                                "Choose a repository to inspect its files, memory estimate and local engine support."
                            ))
                    }
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var hardware: some View {
        HStack(spacing: 13) {
            Image(systemName: "cpu").font(.title2).foregroundStyle(ui.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(StudioHardware.chip)  ·  \(browser.mac.memory >> 30) GB unified memory").bold()
                Text(
                    "\(browser.mac.workingBudget.diskLabel) model budget  ·  \(browser.mac.free?.diskLabel ?? "Unknown") free on disk"
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Refresh", systemImage: "arrow.clockwise") { browser.mac = .current }
                .labelStyle(.iconOnly).buttonStyle(.plain)
        }.padding(15).background(ui.accent.opacity(0.07), in: .rect(cornerRadius: ui.corner(.card)))
    }

    private var compare: some View {
        let scale = comparison.map { browser.fit($0).resident }.max() ?? 0
        return HStack(alignment: .top) {
            ForEach(comparison) { item in
                VStack(alignment: .leading, spacing: ui.layout.tight) {
                    HStack {
                        Text(item.name).bold().lineLimit(2).truncationMode(.middle)
                        Spacer()
                        Button("Remove", systemImage: "xmark") {
                            comparison.removeAll { $0.id == item.id }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.plain)
                    }
                    Text(item.model.id).lineLimit(1).truncationMode(.middle)
                    Text("\(item.bytes.diskLabel) download")
                    Text("~\(browser.fit(item).resident.diskLabel) memory")
                    BudgetGauge(bytes: browser.fit(item).resident, budget: browser.mac.workingBudget, scale: scale)
                    Text(browser.fit(item).level.rawValue).foregroundStyle(ui.accent)
                }.font(.callout).padding(ui.layout.inset).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: ui.corner(.inset)))
            }
            if comparison.count == 1 {
                Text("Select another variant to compare.").foregroundStyle(.secondary).frame(
                    maxWidth: .infinity)
            }
        }
    }

    private var library: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ui.layout.padding) {
                if !store.engine.standalone { ModelIdentityView(placement: .header) }
                Text("On this Mac").font(ui.type.controlTitle)
                hardware
                let root = store.engine.standalone ? LocalInstallation.root : store.engine.root
                ForEach([Weights.focus, .imprint], id: \.self) { weight in
                    if weight.available(root) {
                        installed(.installed(weight), name: weight.displayName, receipt: nil)
                    }
                }
                ForEach(catalog.imports) { asset in
                    let receipt = catalog.receipts.first { $0.id == asset.id }
                    installed(
                        .imported(asset),
                        name: receipt?.package.model.id ?? StudioSource.imported(asset).title,
                        receipt: receipt)
                }
                if catalog.imports.isEmpty && !Weights.focus.available(root) && !Weights.imprint.available(root) {
                    RecoveryView(motif: .download, title: "Choose your first model",
                                 detail: "Review the memory estimate, then test the model locally before switching.") {
                        Button("Discover models") { page = .discover }.buttonStyle(PrimaryAction())
                    }
                }
                Button("Import local files…") { catalog.importModel(in: store) }
                    .disabled(catalog.busy || store.busy || store.locked || store.setup.running)
            }.padding(25).frame(maxWidth: 760, alignment: .leading)
        }
    }
    private func installed(_ source: StudioSource, name: String, receipt: ModelReceipt?) -> some View {
        let active =
            store.engine.online && !catalog.switching
            && (store.engine.profile.deployment?.source ?? .installed(store.engine.profile.weights))
                == source
        return LocalModelCard(
            source: source, name: name, receipt: receipt, mac: browser.mac,
            root: store.engine.standalone ? LocalInstallation.root : store.engine.root,
            status: active ? store.engineStatus : nil
        ) { choice in
            let same = active && choice?.profile(for: source) == store.engine.profile
            if let asset = source.asset, let request = LibraryRemoval(asset, receipts: catalog.receipts) {
                Menu {
                    Button("Move local copy to Trash…", role: .destructive) { removal = request }
                        .disabled(active || !store.canChangeEngine || catalog.pending != nil || store.recoveryIssue != nil)
                } label: {
                    Label("Manage local copy", systemImage: "ellipsis.circle")
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().labelStyle(.iconOnly)
                    .help(active ? "Switch models before removing this copy" : "Manage local copy")
            }
            Button(same ? "In use" : "Test and use") {
                guard let choice else { return }
                start = SwitchRequest(source: source, choice: choice, recovery: store.recoveryIssue != nil)
            }.buttonStyle(PrimaryAction())
                .disabled(same || choice == nil || !store.canChangeEngine
                    || (store.engine.online && !store.engine.owns)
                    || (store.engine.standalone && !LocalInstallation.hasCore && !LocalInstallation.hasFull))
        }
    }
    private var downloads: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Downloads & updates").font(.title.bold())
                if let item = catalog.pending {
                    Text(item.model.id).bold().textSelection(.enabled)
                    Text("\(item.name) · Revision \((item.model.revision ?? "").prefix(8))")
                        .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    Text(store.setup.running ? store.setup.event?.message ?? catalog.status : catalog.status).foregroundStyle(.secondary)
                    ProgressView(value: Double(catalog.progress), total: Double(item.bytes))
                    HStack {
                        Text("\(catalog.progress.diskLabel) of \(item.bytes.diskLabel)")
                        Spacer()
                        if item.bytes > catalog.progress {
                            Text("\((item.bytes - catalog.progress).diskLabel) remaining").foregroundStyle(.secondary)
                        }
                    }.monospacedDigit().font(.callout)
                    if item.model.gated {
                        Button(connected ? "Manage read token" : "Connect Hugging Face") { account = true }
                            .buttonStyle(.link).disabled(catalog.downloading)
                    }
                    if catalog.downloading {
                        Button("Pause") { catalog.pause() }
                    } else {
                        HStack {
                            Button("Resume") { catalog.download(item, in: store) }.buttonStyle(PrimaryAction())
                            Button("Discard…", role: .destructive) { discard = item }
                        }.disabled(catalog.busy || store.locked || store.setup.running)
                    }
                } else {
                    Label(
                        catalog.status.isEmpty ? "No pending model downloads" : catalog.status,
                        systemImage: "checkmark.circle")
                }
                if !store.engine.standalone
                    && store.engine.root.standardizedFileURL.path == LocalInstallation.core.path
                {
                    if LocalInstallation.hasFull {
                        Text("Reopen 0xTensor to use Max Plus and Swift Imprint.")
                    } else if !store.setup.insufficientMemory {
                        if store.setup.running && !catalog.downloading {
                            if let progress = store.setup.event?.fraction {
                                ProgressView(value: progress)
                            }
                            Button("Pause setup") { store.setup.cancel() }
                        } else {
                            Button(
                                store.setup.canResume
                                    ? "Resume starter models…" : "Add Max Plus and Swift Imprint…"
                            ) { confirmStarter = true }
                            .disabled(store.updates.busy)
                        }
                    }
                }
                RuntimeMaintenance()
                UpdateSettings()
            }.padding(24).frame(maxWidth: 640, alignment: .leading)
        }
    }
}
