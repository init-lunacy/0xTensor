import SwiftUI

struct Sidebar: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    @Environment(\.openSettings) private var settings
    @AppStorage("sidebar") private var sidebar = true
    @FocusState private var searching: Bool
    @State private var sections: [HistorySection] = []
    @State private var filter: HistoryFilter = .all
    @State private var collapsed = Set<HistoryPeriod>()
    private var filtering: Bool { !store.search.isEmpty || filter != .all }

    private func refresh() {
        sections = HistorySection.sections(store.saved, query: store.search, filter: filter)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer(minLength:72)
                Text("0xTensor").font(.system(size:ui.type.control,weight:.semibold)).tracking(-0.25)
                Spacer(minLength:2)
                Glyph("sidebar.left", "Hide sidebar  ⌃⌘S") { sidebar = false }
            }.frame(height: 45).background(WindowDragGestureArea())
            NewChatButton(selected:store.selection == nil && !store.temporary) {
                store.newChat()
                filter = .all
            }.disabled(store.importing)
            searchBar(sections.first?.chats.first).shortcutPulse("⌘K").padding(.top, 5)
            if filter != .all {
                Button {
                    filter = .all
                } label: {
                    Label(filter.rawValue, systemImage: "xmark.circle.fill")
                        .font(.callout).foregroundStyle(ui.accent)
                        .padding(.horizontal, ui.layout.small).padding(.vertical, 5)
                }.buttonStyle(SoftButton()).help("Remove filter")
                    .padding(.top, 5).transition(.opacity)
            }
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        if let id = store.temporaryID, !filtering {
                            Button {
                                store.select(id)
                            } label: {
                                Label("Temporary chat", systemImage: "circle.dashed")
                                    .padding(.horizontal,ui.layout.inset)
                                    .frame(maxWidth:.infinity,minHeight:ui.layout.railRow,alignment:.leading)
                                    .railSelection(store.selection == id, showsStroke: false)
                            }.buttonStyle(SoftButton()).id(id)
                        }
                        if sections.isEmpty {
                            emptyState
                        } else {
                            if !filtering && sections.first?.id != .pinned {
                                Label("Drop here to pin", systemImage: "pin")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                                    .padding(.leading, 10).contentShape(Rectangle())
                                    .modifier(PinTarget())
                            }
                            ForEach(sections) { section in
                                let expanded = filtering || !collapsed.contains(section.id)
                                SectionHeading(section: section, open: expanded, fixed: filtering) {
                                    if expanded {
                                        collapsed.insert(section.id)
                                    } else {
                                        collapsed.remove(section.id)
                                    }
                                }
                                .modifier(PinTarget(enabled: section.id == .pinned))
                                if expanded {
                                    ForEach(Array(section.chats.enumerated()), id: \.element.id) { index, chat in
                                        ChatRow(chat: chat)
                                            .draggable(HistoryTransfer(id: chat.id)) {
                                                Label("Move chat", systemImage: "pin").padding(8)
                                            }
                                            .modifier(PinTarget(anchor: chat.id, enabled: chat.pinned))
                                            .id(chat.id)
                                            .modifier(EntryMotion(index: filtering ? index : 0))
                                            .transition(.opacity.combined(with: .offset(y: -4)))
                                    }
                                }
                            }
                        }
                    }.padding(.vertical, 9)
                        .animation(ui.motion.reveal, value: collapsed)
                }.scrollIndicators(.hidden)
                    .onChange(of: store.selection) { _, id in
                        guard let id else { return }
                        if let section = sections.first(where: { $0.chats.contains { $0.id == id } }) {
                            collapsed.remove(section.id)
                        }
                        scroll.scrollTo(id)
                    }
            }
            footer
        }.railTrack().padding(.horizontal, ui.layout.inset).padding(.bottom, 11).background(RailSurface())
            .animation(ui.motion.reveal, value: filter)
            .onChange(of: store.historyRevision, initial: true) { refresh() }
            .onChange(of: store.search) { refresh() }
            .onChange(of: filter) { refresh() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refresh()
            }
            .onChange(of: store.focusSearch, initial: true) { _, request in
                if request {
                    searching = true
                    store.focusSearch = false
                }
            }
    }

    private func searchBar(_ first: ThreadRecord?) -> some View {
        @Bindable var store = store
        return SearchRow(focused: searching, style: .sidebar) {
            TextField(
                "Search chats", text: $store.search,
                prompt: Text("Search chats").foregroundColor(.secondary)
            )
            .textFieldStyle(.plain).focused($searching)
            .onSubmit {
                guard let first else { return }
                store.select(first.id)
                searching = false
            }
            .onExitCommand {
                if filtering {
                    store.search = ""
                    filter = .all
                } else {
                    searching = false
                    store.focusTicket += 1
                }
            }
            if !store.search.isEmpty {
                Glyph("xmark.circle.fill", "Clear search", size: 12) {
                    store.search = ""
                    searching = true
                }.foregroundStyle(.secondary)
            } else if !searching {
                KeyHint("⌘K")
            }
            Menu {
                Picker("Filter chats", selection: $filter) {
                    ForEach(HistoryFilter.allCases, id: \.self) { option in
                        Label(option.rawValue, systemImage: option.symbol).tag(option)
                    }
                }.pickerStyle(.inline)
            } label: {
                Image(
                    systemName: filter == .all
                        ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
                )
                .foregroundStyle(filter == .all ? Color.secondary : ui.accent)
                .font(.system(size: ui.type.icon)).frame(width: 21, height: 27)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Filter chats").help("Filter chats")
        }
    }

    private var emptyState: some View {
        VStack(spacing: ui.layout.small) {
            MatrixMark(filtering ? .search : .settled, scale: .inline, suspended: true)
                .foregroundStyle(ui.accent)
            Text(filtering ? "No matching chats" : "No conversations yet").fontWeight(.medium)
            if filtering {
                Button("Clear search and filters") {
                    store.search = ""
                    filter = .all
                }
                .buttonStyle(.link).foregroundStyle(ui.accent)
            } else {
                Text("Saved chats will appear here.").font(.callout).foregroundStyle(.secondary)
            }
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 32)
    }

    private var footer: some View {
        VStack(spacing: 4) {
            Divider().padding(.bottom, 8)
            VStack(spacing: 2) {
                shortcut("Models", "square.stack.3d.up", "⌥⌘L") { store.panel = .models }.disabled(!store.ready)
                shortcut("Memory", "brain", "⇧⌘M") { store.panel = .memory }.disabled(!store.ready)
                RailButton(title: store.phone.stage.label, icon: store.phone.stage.icon, selected: false, compact: true) {
                    store.settingsPage = .phone
                    settings()
                }.animation(ui.motion.feedback, value: store.phone.stage.label)
                shortcut("Settings", "gearshape", "⌘,") { settings() }
            }
            .padding(3)
            .background(ui.accent.opacity(0.055), in: .rect(cornerRadius: ui.corner(.inset)))
            .padding(.bottom, 4)
            Button { store.panel = .status } label: {
                let status = store.engineStatus
                HStack(spacing:ui.layout.gap) {
                    EngineBloom(state: EngineBloomState(status), size: 16)
                    Text(status.model).font(.system(size:11,weight:.medium))
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength:0)
                    Text(status.state.label).font(ui.type.metricLabel)
                        .foregroundStyle(InterfaceTheme.muted).lineLimit(1).layoutPriority(1)
                }.padding(.horizontal,ui.layout.inset).frame(height:ui.layout.railRow)
            }.buttonStyle(SoftButton(.row)).shortcutPulse("⌥⌘I").help(store.engineStatus.model + " · Engine status  ⌥⌘I")
        }
    }

    private func shortcut(
        _ title: String, _ icon: String, _ hint: String, action: @escaping () -> Void
    ) -> some View {
        RailButton(title:title,icon:icon,selected:false,hint:hint,compact:true,action:action)
    }
}

private struct SectionHeading: View {
    @Environment(\.tensorTheme) private var ui
    let section: HistorySection
    let open: Bool
    let fixed: Bool
    let toggle: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: toggle) {
            HStack(spacing: ui.layout.tight) {
                Text(section.id.rawValue)
                Text("\(section.chats.count)").font(.caption.monospacedDigit()).opacity(0.8)
                Spacer()
                if !fixed {
                    Image(systemName: "chevron.right").font(.system(size: ui.type.micro, weight: .bold))
                        .rotationEffect(.degrees(open ? 90 : 0)).opacity(hover || !open ? 1 : 0.5)
                }
            }.foregroundStyle(.secondary).font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 11).frame(height: 22).contentShape(Rectangle())
        }.buttonStyle(.plain).allowsHitTesting(!fixed).padding(.top, 7)
            .onHover { hover = $0 }.animation(ui.motion.touch, value: hover)
            .accessibilityValue(fixed ? "" : open ? "Expanded" : "Collapsed")
    }
}

private struct ChatRow: View {
    @Environment(\.tensorTheme) private var ui
    let chat: ThreadRecord
    @Environment(Workspace.self) private var store
    @AppStorage("historyPreviews") private var previews = false
    @State private var hover = false
    @FocusState private var menuFocused: Bool
    private var selected: Bool { store.selection == chat.id }
    private var query: String { store.search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var icon: String? {
        if chat.pinned { return "pin" }
        guard let turn = chat.turns.last else { return nil }
        if !turn.attachments.isEmpty { return "paperclip" }
        return turn.mode == .local ? nil : turn.mode.symbol
    }
    var body: some View {
        HStack(spacing: 3) {
            Button {
                store.select(chat.id)
            } label: {
                HStack(spacing: 9) {
                    if let icon {
                        Image(systemName:icon).font(.system(size:ui.type.detail))
                            .foregroundStyle(selected ? ui.accent : InterfaceTheme.muted).frame(width:15)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HistoryMatch(text: chat.title, query: query)
                            .fontWeight(selected ? .medium : .regular)
                        if let match = chat.matchExcerpt(query) {
                            HistoryMatch(text: match, query: query).font(.caption).lineLimit(2).foregroundStyle(.secondary)
                        } else if previews, let last = chat.turns.last {
                            Text(String(last.question.prefix(120))).font(.caption).foregroundStyle(
                                .secondary)
                        }
                    }.lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(minHeight: ui.layout.railRow).padding(.vertical, previews || !query.isEmpty ? 5 : 0).contentShape(Rectangle())
            }.buttonStyle(.plain).help(chat.title).accessibilityAddTraits(selected ? .isSelected : [])
            if store.running == chat.id && !selected {
                if store.presence.waitingForReply {
                    ThinkingMatrix(size:.compact)
                } else {
                    Image(systemName:"text.alignleft").font(.caption).accessibilityLabel("Responding")
                }
            }
            Menu {
                options
            } label: {
                Image(systemName: "ellipsis").frame(width: 18, height: 27)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Actions for \(chat.title)")
                .focused($menuFocused)
                .opacity(hover || selected || menuFocused ? 1 : 0)
        }.padding(.horizontal,ui.layout.inset)
            .railSelection(selected, hover: hover, showsStroke: false)
            .onHover { hover = $0 }.contextMenu { options }
            .animation(ui.motion.touch, value: hover)
    }
    @ViewBuilder private var options: some View {
        Button(chat.pinned ? "Unpin" : "Pin", systemImage: "pin") { store.pin(chat.id) }
        if chat.pinned {
            Button("Move to top", systemImage: "arrow.up.to.line") { store.movePin(chat.id) }
        }
        Button("Rename…", systemImage: "pencil") { store.renaming = chat.id }
        Button("Export Markdown…", systemImage: "square.and.arrow.up") {
            if let current = store.saved.first(where: { $0.id == chat.id }) { store.export(current) }
        }
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) { store.pendingDelete = chat.id }
            .disabled(store.running == chat.id || store.importing)
    }
}
