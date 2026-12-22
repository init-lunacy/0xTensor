import SwiftUI

struct Home: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    @AppStorage("sidebar") private var sidebar = true
    @AppStorage("interface.sidebarWidth") private var railWidth = Double(InterfaceTheme.Layout.sidebar)
    @State private var railDrag: CGFloat = 0
    @AppStorage("showStarters") private var showStarters = true
    @State private var dropping = false
    @State private var title = ""
    @State private var space = ChatMotion()

    private var empty: Bool { store.current?.turns.isEmpty != false }
    var body: some View {
        @Bindable var store = store
        ZStack {
            if store.locked {
                ContentUnavailableView {
                    Label("0xTensor is locked", systemImage: "lock.shield")
                } actions: {
                    Button("Unlock") { Task { await store.unlock() } }.buttonStyle(PrimaryAction())
                }
            } else if let problem = store.loadIssue {
                ContentUnavailableView {
                    Label("History unavailable", systemImage: "lock.trianglebadge.exclamationmark")
                } description: {
                    Text(problem)
                } actions: {
                    Button("Try again") { Task { await store.start() } }
                }
            } else {
                HStack(spacing: 0) {
                    if sidebar {
                        Sidebar().frame(width:RailDivider.bounded(railWidth+railDrag))
                            .overlay(alignment:.trailing) {
                                RailDivider(width:$railWidth,translation:$railDrag,baseline:InterfaceTheme.Layout.sidebar)
                                    .offset(x:3)
                            }
                            .transition(ui.motion.slide(from:.leading))
                        Rectangle().fill(ui.border).frame(width:1)
                    }
                    VStack(spacing: 0) {
                        titlebar
                        PhoneHandoffBar()
                        if empty {
                            Spacer(minLength: 6)
                            Welcome().transition(.identity)
                            Spacer().frame(height: 22)
                        } else if let chat = store.current {
                            Transcript(thread: chat).modifier(PaneArrival()).id(chat.id).transition(.identity)
                        }
                        VStack(spacing: ui.layout.inset) {
                            if store.busy && [.idle, .restoring].contains(store.engine.status.state)
                            {
                                Label("Waking the model…", systemImage: "moon.stars").font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let banner = store.banner {
                                HStack {
                                    Label(banner, systemImage: "exclamationmark.triangle").font(.callout)
                                        .lineLimit(3).textSelection(.enabled)
                                    Spacer()
                                    Glyph("xmark", "Dismiss", size: 11) { store.banner = nil }
                                }.padding(.horizontal, ui.layout.gap).background(
                                    .orange.opacity(0.1), in: .rect(cornerRadius: ui.corner(.inset)))
                            }
                            engineNotice
                            Composer().shortcutPulse("⌘L")
                            if empty && !store.temporary && showStarters {
                                Suggestions(visible: store.draft.text.isEmpty && store.draft.uploads.isEmpty && !store.importing).padding(
                                    .top, 6
                                ).transition(.opacity)
                            }
                            if !empty || store.temporary {
                                Text(
                                    store.temporary
                                        ? "Temporary · No history or memory. The engine can still cache prompts."
                                        : "0xTensor can make mistakes. Check important information."
                                )
                                .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .modifier(ComposerAnchor(empty: empty))
                        .frame(maxWidth: InterfaceTheme.Layout.columnWidth).padding(.horizontal, 32)
                        .padding(.bottom, empty ? 0 : 16)
                        if empty {
                            Spacer(minLength: 16)
                            Spacer().frame(height: 46)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .animation(ui.motion.reveal, value: store.engine.online)
                        .background(InterfaceTheme.canvas)
                }.ignoresSafeArea(.container, edges: .top)
                    .animation(ui.motion.travel, value: sidebar)
                    .animation(ui.motion.touch, value: dropping)
                    .overlay {
                        if dropping {
                            RoundedRectangle(cornerRadius: ui.corner(.composer)).fill(ui.dropTarget)
                                .overlay {
                                    Label("Drop images or PDFs", systemImage: "arrow.down.doc").font(
                                        .title2.weight(.semibold))
                                }
                                .overlay {
                                    DropBoundary()
                                }.padding(13)
                                .allowsHitTesting(false)
                        }
                    }
                    .dropDestination(for: URL.self) { urls, _ in
                        let files = urls.filter(\.isFileURL)
                        if !files.isEmpty { store.attach(files) }
                        return !files.isEmpty
                    } isTargeted: {
                        dropping = $0
                    }
            }
        }
        .coordinateSpace(name: "chat")
        .environment(\.chatMotion, space)
        .onChange(of: store.locked) { if store.locked { space.reset() } }
        .transformEnvironment(\.motionBudget) { $0.generating = store.busy }
        .frame(minWidth: sidebar ? 874 : 640, minHeight: 590).background(InterfaceTheme.canvas)
        .overlay(alignment: .top) {
            if !store.locked, let message = store.notice {
                Notice(message: message)
                    .padding(.top, 50).transition(ui.motion.slide(from: .top))
            }
        }.animation(ui.motion.toast, value: store.notice)
        .sheet(item: $store.panel) { panel in
            if !store.locked {
                switch panel {
                case .memory: MemoryPanel()
                case .status: StatusPanel()
                case .models: ModelBrowser(page: store.recoveryIssue == nil ? .discover : .library)
                }
            }
        }
        .sheet(item: $store.preview) { file in AttachmentPreview(upload: file) }
        .onChange(of: store.renaming) { _, id in
            title = store.library.chats.first { $0.id == id }?.title ?? ""
        }
        .alert("Rename chat", isPresented: presented($store.renaming), presenting: store.renaming) {
            id in
            TextField("Chat name", text: $title)
            Button("Cancel", role: .cancel) {}
            Button("Save") { store.rename(id, title: title) }.disabled(
                title.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .alert(
            "Delete this chat?", isPresented: presented($store.pendingDelete),
            presenting: store.pendingDelete
        ) { id in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { store.remove(id) }
        } message: { _ in
            Text("The conversation and its unshared attachments will be removed from this app.")
        }
        .alert("Open external link?", isPresented: presented($store.link), presenting: store.link) {
            url in
            Button("Cancel", role: .cancel) {}
            Button("Open in browser") { NSWorkspace.shared.open(url) }
        } message: { url in
            Text(verbatim: url.absoluteString)
        }
        .confirmationDialog("Discard this temporary chat?", isPresented: $store.discardTemporary) {
            Button("Discard chat", role: .destructive) { store.toggleTemporary() }
        }
    }
    private func presented<T>(_ item: Binding<T?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
    @ViewBuilder private var engineNotice: some View {
        let engine = store.engine
        if !engine.online {
            HStack(spacing: 9) {
                if engine.loading {
                    EngineBloom(state: EngineBloomState(engine.status), size: 22)
                    Text(engine.status.state.label + "…")
                    Spacer()
                    Button("Status") { store.panel = .status }
                } else {
                    if case .failed(let issue) = engine.phase {
                        Text(issue).lineLimit(3)
                    } else {
                        Text("The local engine is stopped.")
                    }
                    Spacer()
                    if store.recoveryIssue != nil {
                        Button("Choose another model") { store.panel = .models }
                    }
                    Button(store.recoveryIssue == nil ? "Start engine" : "Retry restoration") {
                        Task { await store.connectEngine() }
                    }.disabled(!store.canChangeEngine)
                }
            }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, ui.layout.small)
        }
    }
    private var titlebar: some View {
        HStack(spacing: ui.layout.gap) {
            if !sidebar {
                Glyph("sidebar.left", "Show sidebar") { sidebar = true }.padding(.leading, 72)
                Glyph("square.and.pencil", "New chat") { store.newChat() }
            }
            Button {
                store.panel = .models
            } label: {
                ModelIdentityView(placement: .toolbar).frame(height: 29)
            }.buttonStyle(SoftButton()).help("Choose a model")
            if store.temporary { Text("Temporary").foregroundStyle(.secondary) }
            Spacer()
            Glyph("circle.dashed", "Temporary chat  ⇧⌘N", size: 14) {
                store.requestTemporary()
            }.shortcutPulse("⇧⌘N").foregroundStyle(store.temporary ? ui.accent : Color.secondary).disabled(store.busy)
            Menu {
                if let chat = store.current, !store.temporary {
                    Button(chat.pinned ? "Unpin" : "Pin", systemImage: "pin") { store.pin(chat.id) }
                    Button("Rename…", systemImage: "pencil") { store.renaming = chat.id }
                    Button("Export Markdown…", systemImage: "square.and.arrow.up") { store.export(chat) }
                    Divider()
                }
                Button("Memory…", systemImage: "brain") { store.panel = .memory }
                Button("Open web app", systemImage: "safari") { store.engine.openWeb() }.disabled(
                    !store.engine.online)
                Button("Lock 0xTensor", systemImage: "lock") { store.lock() }
                SettingsLink { Label("Settings…", systemImage: "gearshape") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: ui.type.action, weight: .medium)).frame(
                    width: 28, height: 30)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More actions")
        }.frame(height: 46).padding(.horizontal, 17).background(WindowDragGestureArea())
    }
}

struct WindowDragGestureArea: View {
    var body: some View { Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()) }
}
