import MarkdownUI
import SwiftUI

struct ModelBrowser: View {
    enum Page: String, CaseIterable {
        case discover = "Discover"
        case library = "Library"
        case transfers = "Downloads"
    }
    @Environment(Workspace.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var page: Page = .discover
    @State private var browser = ModelDiscovery()
    @State private var account = false
    @State private var review: ModelPackage?
    @State private var confirmDiscard = false
    @State private var confirmStarter = false
    @State private var start: StudioSource?
    @State private var comparison = [ModelPackage]()
    @State private var searchID = UUID()
    @State private var more = false
    private var catalog: ModelCatalog { store.catalog }

    private var content: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Bloom(size: 30, active: catalog.busy)
                Text("Models").font(.title2.bold())
                Spacer()
                Picker("Section", selection: $page) {
                    ForEach(Page.allCases, id: \.self) { Text($0.rawValue) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 300)
                Spacer()
                Button("Hugging Face account", systemImage: "person.crop.circle") { account.toggle() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.title3).help("Hugging Face account")
                    .popover(isPresented: $account) { HubAccount() }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 22).frame(height: 64)
            Divider()
            Group {
                switch page {
                case .discover: discover
                case .library: library
                case .transfers: downloads
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            if let issue = catalog.issue {
                HStack {
                    Label(issue, systemImage: "exclamationmark.triangle").textSelection(.enabled)
                    Spacer()
                    Button("Dismiss") { catalog.issue = nil }
                }.padding(14).background(.orange.opacity(0.08))
            }
            if catalog.busy || (catalog.pending != nil && page != .transfers) {
                HStack {
                    Bloom(size: 22, active: catalog.busy)
                    Text(store.setup.event?.message ?? catalog.status).lineLimit(1)
                    Spacer()
                    if let pending = catalog.pending {
                        ProgressView(value: Double(catalog.progress), total: Double(pending.bytes))
                            .frame(width: 118)
                        Button("Downloads") { page = .transfers }
                    }
                }.padding(14).background(.bar)
            }
        }
        .frame(
            minWidth: 830, idealWidth: 960, maxWidth: 1250, minHeight: 570, idealHeight: 670,
            maxHeight: 850
        )
        .tint(.iris).animation(reduce ? nil : Motion.reveal, value: page)
    }

    private var browsing: some View {
        content
        .task { if !store.locked { await store.lab.studio.refresh() } }
        .onChange(of: store.locked) { _, locked in if locked { dismiss() } }
        .onAppear { if catalog.pending != nil { page = .transfers } }
        .task(id: searchID) {
            if page == .discover { await browser.search(catalog, more: more) }
        }
        .onChange(of: page) { _, next in
            if next == .discover && browser.results.isEmpty && !browser.loading { search() }
            if next == .library { Task { await store.lab.studio.refresh() } }
        }
        .task(id: browser.selection?.id) { if page == .discover { await browser.inspect(catalog) } }
        .task(id: browser.fitsOnly) { await browser.inspectFits(catalog) }
        .onChange(of: catalog.downloading) { old, new in
            if old && !new && catalog.pending == nil {
                page = .library
                Task { await store.lab.studio.refresh() }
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
                "\(package.model.id) · \(package.name)\n\(browser.fit(package).reason)\n\(coreNotice)Review the publisher’s license before continuing. Only download weights you trust."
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
        .alert("Discard partial download?", isPresented: $confirmDiscard) {
            Button("Discard", role: .destructive) { catalog.discard() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Test and switch models?",
            isPresented: Binding<Bool>(get: { self.start != nil }, set: { if !$0 { self.start = nil } }),
            presenting: start
        ) { source in
            Button("Test and use") { catalog.testAndUse(source, in: store) }
        } message: { _ in
            Text(
                "0xTensor will load the model and generate a short local test reply. The model becomes your default only after it responds."
            )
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

    private var discover: some View {
        @Bindable var browser = browser
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search or paste owner/model", text: $browser.query).textFieldStyle(.plain)
                        .onSubmit { search() }
                    Button("Search", systemImage: "arrow.right.circle.fill") { search() }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Color.iris)
                }.padding(10).background(.background, in: .rect(cornerRadius: 10))
                HStack {
                    Picker("Order", selection: $browser.sort) {
                        ForEach(ModelDiscovery.Sort.allCases, id: \.self) { Text($0.rawValue) }
                    }.labelsHidden().onChange(of: browser.sort) { search() }
                    Spacer()
                    Toggle("Fits my Mac", isOn: $browser.fitsOnly).toggleStyle(.button).controlSize(
                        .small)
                }
                if browser.loading || browser.fitting {
                    ProgressView(browser.fitting ? "Checking variants…" : "Searching Hugging Face…")
                        .controlSize(.small)
                }
                if let message = browser.problem {
                    Text(message).foregroundStyle(.secondary).textSelection(.enabled)
                    Button("Try again") { search() }
                }
                ScrollView {
                    LazyVStack(spacing: 5) {
                        if browser.visible.isEmpty && !browser.loading && !browser.fitting
                            && browser.problem == nil
                        {
                            Text(
                                browser.fitsOnly
                                    ? "No estimated fits here. Turn off the filter to inspect every result."
                                    : "No matches. Try a publisher or model name."
                            )
                            .foregroundStyle(.secondary).padding(.top, 28)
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
                                    .background(
                                        Color.iris.opacity(model.id == browser.selection?.id ? 0.13 : 0),
                                        in: .rect(cornerRadius: 11))
                            }.buttonStyle(SoftButton(radius: 11))
                        }
                        if browser.results.count == browser.limit && browser.limit < 100 {
                            Button("Show more") { search(more: true) }.disabled(
                                browser.loading || browser.fitting)
                        }
                    }
                }
            }.padding(14).frame(width: 292).background(RailSurface())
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
                                compare: $comparison, install: { review = $0 }
                            ).id(selected.id)
                        } else if let issue = browser.detailProblem {
                            Text(issue).foregroundStyle(.secondary)
                            Button("Retry") { Task { await browser.inspect(catalog) } }
                        } else {
                            ProgressView("Inspecting files…")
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
            Image(systemName: "cpu").font(.title2).foregroundStyle(Color.iris)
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
        }.padding(15).background(Color.iris.opacity(0.07), in: .rect(cornerRadius: 14))
    }

    private var compare: some View {
        HStack(alignment: .top) {
            ForEach(comparison) { item in
                VStack(alignment: .leading, spacing: 6) {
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
                    Text(browser.fit(item).level.rawValue).foregroundStyle(Color.iris)
                }.font(.callout).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 12))
            }
            if comparison.count == 1 {
                Text("Select another variant to compare.").foregroundStyle(.secondary).frame(
                    maxWidth: .infinity)
            }
        }
    }

    private var library: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("On this Mac").font(.title.bold())
                let root = store.engine.standalone ? LocalInstallation.root : store.engine.root
                ForEach([Weights.focus, .imprint], id: \.self) { weight in
                    if weight.available(root) {
                        installed(.installed(weight), name: weight.displayName, receipt: nil)
                    }
                }
                ForEach(store.lab.studio.imports) { asset in
                    let receipt = catalog.receipts.first { $0.id == asset.id }
                    installed(
                        .imported(asset),
                        name: receipt?.package.model.id ?? StudioSource.imported(asset).title,
                        receipt: receipt)
                }
                if store.lab.studio.imports.isEmpty && !Weights.focus.available(root) {
                    ContentUnavailableView(
                        "Your first model", systemImage: "square.and.arrow.down",
                        description: Text(
                            "Pick a model in Discover, then test it here before switching."))
                }
                if !store.engine.standalone {
                    Button("Import local files…") { store.lab.studio.importModel(store) }
                        .disabled(catalog.busy || store.lab.running || store.busy)
                    if let message = store.lab.studio.message {
                        Text(message).foregroundStyle(.secondary)
                    }
                }
            }.padding(25).frame(maxWidth: 760, alignment: .leading)
        }
    }
    private func installed(_ source: StudioSource, name: String, receipt: ModelReceipt?) -> some View {
        let active =
            store.engine.online
            && (store.engine.profile.deployment?.source ?? .installed(store.engine.profile.weights))
                == source
        return HStack(spacing: 14) {
            Image(systemName: active ? "checkmark.circle.fill" : "shippingbox").font(.title2)
                .foregroundStyle(Color.iris)
            VStack(alignment: .leading, spacing: 5) {
                Text(name).font(.headline).textSelection(.enabled)
                if let receipt {
                    Text(receipt.package.name).font(.caption).foregroundStyle(.secondary)
                    if let date = receipt.checked, receipt.checkedOn == StudioHardware.chip {
                        Text("Reply verified \(date.formatted(date: .abbreviated, time: .shortened))")
                        if let rate = receipt.tokensPerSecond {
                            Text(String(format: "Last test · %.1f tok/s", rate))
                        }
                    }
                }
                Text(StudioHardware.availability(source).map(\.label).joined(separator: "  ·  ")).font(
                    .caption
                ).foregroundStyle(.secondary)
            }
            Spacer()
            if !store.engine.standalone && ProcessInfo.processInfo.physicalMemory >= 16 << 30 {
                Button("Tune") {
                    store.lab.studio.select(source)
                    store.panel = .tune
                }
            }
            Button(active ? "In use" : "Test and use") { start = source }.buttonStyle(.borderedProminent)
                .disabled(
                    active
                        || (store.engine.standalone && !LocalInstallation.hasCore
                            && !LocalInstallation.hasFull)
                )
        }.padding(16).background(Color.mist, in: .rect(cornerRadius: 15))
            .disabled(
                catalog.busy || store.busy || store.lab.running || store.engine.loading
                    || store.setup.running)
    }
    private var downloads: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Downloads & updates").font(.title.bold())
                if let item = catalog.pending {
                    Text(item.model.id).bold()
                    Text(store.setup.event?.message ?? catalog.status).foregroundStyle(.secondary)
                    ProgressView(value: Double(catalog.progress), total: Double(item.bytes))
                    Text("\(catalog.progress.diskLabel) of \(item.bytes.diskLabel)").monospacedDigit()
                    if catalog.downloading {
                        Button("Pause") { catalog.pause() }
                    } else {
                        HStack {
                            Button("Resume") { catalog.download(item, in: store) }.buttonStyle(
                                .borderedProminent)
                            Button("Discard…", role: .destructive) { confirmDiscard = true }
                        }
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
