import SwiftUI

struct Home: View {
    @Environment(Workspace.self) private var store
    @AppStorage("sidebar") private var sidebar = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("showStarters") private var showStarters = true
    @State private var dropping = false
    @State private var title = ""

    private var empty: Bool { store.current?.turns.isEmpty != false }
    var body: some View {
        @Bindable var store = store
        ZStack {
            if store.locked {
                ContentUnavailableView {
                    Label("0xTensor is locked", systemImage: "lock.shield")
                } actions: {
                    Button("Unlock") { Task { await store.unlock() } }.buttonStyle(.borderedProminent)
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
                        Sidebar().frame(width: 257).transition(
                            reduce ? .identity : .move(edge: .leading).combined(with: .opacity))
                        Divider()
                    }
                    VStack(spacing: 0) {
                        titlebar
                        if empty {
                            Spacer(minLength: 6)
                            Welcome().transition(.opacity)
                            Spacer().frame(height: 28)
                        } else if let chat = store.current {
                            Transcript(thread: chat).id(chat.id).transition(.opacity)
                        }
                        VStack(spacing: 12) {
                            if store.engine.online && store.engine.stats?.weights.released == true
                                && store.busy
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
                                }.padding(.horizontal, 10).background(
                                    .orange.opacity(0.1), in: .rect(cornerRadius: 12))
                            }
                            if store.lab.running {
                                Button(store.lab.status) { store.panel = .studio }.controlSize(.small)
                            } else {
                                engineNotice
                            }
                            Composer()
                            if empty && !store.temporary && showStarters {
                                Suggestions(visible: !store.draft.ready && !store.importing).padding(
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
                        }.frame(maxWidth: 735).padding(.horizontal, 32).padding(.bottom, empty ? 0 : 16)
                        if empty {
                            Spacer(minLength: 16)
                            Spacer().frame(height: 46)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .animation(reduce ? nil : Motion.reveal, value: empty)
                        .animation(reduce ? nil : Motion.touch, value: store.selection)
                        .animation(reduce ? nil : Motion.reveal, value: store.engine.online)
                        .background {
                            Color(nsColor: .textBackgroundColor)
                            if empty {
                                RadialGradient(
                                    colors: [Color.iris.opacity(0.055), .clear], center: .center,
                                    startRadius: 10, endRadius: 465
                                ).allowsHitTesting(false)
                            }
                        }
                }.ignoresSafeArea(.container, edges: .top)
                    .animation(reduce ? nil : Motion.travel, value: sidebar)
                    .animation(reduce ? nil : Motion.touch, value: dropping)
                    .overlay {
                        if dropping {
                            RoundedRectangle(cornerRadius: 22).fill(.ultraThinMaterial)
                                .overlay {
                                    Label("Drop images or PDFs", systemImage: "arrow.down.doc").font(
                                        .title2.weight(.semibold))
                                }
                                .overlay {
                                    RoundedRectangle(cornerRadius: 22).stroke(
                                        Color.iris, style: StrokeStyle(lineWidth: 2, dash: [6]))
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
        .frame(minWidth: sidebar ? 874 : 640, minHeight: 590)
        .overlay(alignment: .top) {
            if let message = store.notice {
                Text(message).padding(.horizontal, 14).padding(.vertical, 9).background(
                    .thickMaterial, in: Capsule()
                ).shadow(radius: 3)
                    .padding(.top, 50).transition(.opacity.combined(with: .move(edge: .top)))
            }
        }.animation(reduce ? nil : .smooth(duration: 0.18), value: store.notice)
        .sheet(item: $store.panel) { panel in
            if !store.locked {
                switch panel {
                case .memory: MemoryPanel()
                case .status: StatusPanel()
                case .studio: ModelStudio()
                case .models: ModelBrowser()
                case .tune: ModelStudio(page: .autopilot)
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
                    ProgressView().controlSize(.small)
                    Text(
                        engine.phase == .checking
                            ? "Connecting to Max Plus…" : "Loading the model on your Mac…")
                    Spacer()
                    Button("Status") { store.panel = .status }
                } else {
                    if case .failed(let issue) = engine.phase {
                        Text(issue).lineLimit(3)
                    } else {
                        Text("The local engine is stopped.")
                    }
                    Spacer()
                    Button("Start engine") { engine.start() }
                }
            }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 8)
        }
    }
    private var titlebar: some View {
        HStack(spacing: 10) {
            if !sidebar {
                Glyph("sidebar.left", "Show sidebar") { sidebar = true }.padding(.leading, 72)
                Glyph("square.and.pencil", "New chat") { store.newChat() }
            }
            Button {
                store.panel = .studio
            } label: {
                HStack(spacing: 6) {
                    Text(store.engine.profile.label).font(.system(size: 16, weight: .semibold))
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }.padding(.horizontal, 7).frame(height: 29)
            }.buttonStyle(SoftButton()).help("Choose a model, engine or search provider")
            if store.temporary { Text("Temporary").foregroundStyle(.secondary) }
            Spacer()
            Glyph("circle.dashed", "Temporary chat  ⇧⌘N", size: 17) {
                store.requestTemporary()
            }.foregroundStyle(store.temporary ? Color.iris : Color.secondary).disabled(store.busy)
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
                Image(systemName: "ellipsis").font(.system(size: 17, weight: .medium)).frame(
                    width: 28, height: 30)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More actions")
        }.frame(height: 52).padding(.horizontal, 17).background(WindowDragGestureArea())
    }
}

struct WindowDragGestureArea: View {
    var body: some View { Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()) }
}
