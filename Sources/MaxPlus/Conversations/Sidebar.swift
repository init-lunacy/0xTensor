import SwiftUI

struct Sidebar: View {
    @Environment(Workspace.self) private var store
    @Environment(\.openSettings) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduce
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
                Spacer()
                Glyph("sidebar.left", "Hide sidebar  ⌃⌘S") { sidebar = false }
            }.frame(height: 45).background(WindowDragGestureArea())
            Button {
                store.newChat()
                filter = .all
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "square.and.pencil").font(.system(size: 15, weight: .semibold))
                    Text("New chat").fontWeight(.semibold)
                    Spacer()
                    KeyHint("⌘N")
                }.padding(.horizontal, 12).frame(height: 39).foregroundStyle(Color.iris)
                    .background(Color.iris.opacity(0.12), in: .rect(cornerRadius: 12))
            }.buttonStyle(SoftButton(radius: 12)).disabled(store.importing)
            searchBar(sections.first?.chats.first).padding(.top, 9)
            if filter != .all {
                Button {
                    filter = .all
                } label: {
                    Label(filter.rawValue, systemImage: "xmark.circle.fill")
                        .font(.callout).foregroundStyle(Color.iris)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                }.buttonStyle(SoftButton()).help("Remove filter")
                    .padding(.top, 5).transition(.opacity)
            }
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        if let id = store.temporaryID, !filtering {
                            Button {
                                store.select(id)
                            } label: {
                                Label("Temporary chat", systemImage: "circle.dashed")
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                                    .background(
                                        store.selection == id ? Color.iris.opacity(0.1) : .clear,
                                        in: .rect(cornerRadius: 10))
                            }.buttonStyle(SoftButton()).id(id)
                        }
                        if sections.isEmpty {
                            emptyState
                        } else {
                            ForEach(sections) { section in
                                let expanded = filtering || !collapsed.contains(section.id)
                                SectionHeading(section: section, open: expanded, fixed: filtering) {
                                    if expanded {
                                        collapsed.insert(section.id)
                                    } else {
                                        collapsed.remove(section.id)
                                    }
                                }
                                if expanded {
                                    ForEach(section.chats) { chat in
                                        ChatRow(chat: chat).id(chat.id)
                                            .transition(.opacity.combined(with: .offset(y: -4)))
                                    }
                                }
                            }
                        }
                    }.padding(.vertical, 9)
                        .animation(reduce ? nil : Motion.reveal, value: collapsed)
                }.scrollIndicators(.hidden)
                    .onChange(of: store.selection) { _, id in
                        guard let id else { return }
                        if let section = sections.first(where: { $0.chats.contains { $0.id == id } }) {
                            collapsed.remove(section.id)
                        }
                        withAnimation(reduce ? nil : Motion.reveal) { scroll.scrollTo(id) }
                    }
            }
            footer
        }.padding(.horizontal, 12).padding(.bottom, 11).background(RailSurface())
            .animation(reduce ? nil : Motion.reveal, value: filter)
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
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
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
                .foregroundStyle(filter == .all ? Color.secondary : Color.iris)
                .font(.system(size: 15)).frame(width: 21, height: 27)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Filter chats").help("Filter chats")
        }.padding(.leading, 12).padding(.trailing, 8).frame(height: 35)
            .background(.background.opacity(0.48), in: .rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10).stroke(
                    searching ? Color.iris.opacity(0.65) : Color.primary.opacity(0.08))
            }
            .animation(reduce ? nil : Motion.touch, value: searching)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: filtering ? "magnifyingglass" : "bubble.left.and.bubble.right")
                .font(.system(size: 22, weight: .light)).foregroundStyle(Color.iris)
                .frame(width: 42, height: 42).background(Color.iris.opacity(0.08), in: Circle())
            Text(filtering ? "No matching chats" : "No conversations yet").fontWeight(.medium)
            if filtering {
                Button("Clear search and filters") {
                    store.search = ""
                    filter = .all
                }
                .buttonStyle(.link).foregroundStyle(Color.iris)
            } else {
                Text("Saved chats will appear here.").font(.callout).foregroundStyle(.secondary)
            }
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 32)
    }

    private var footer: some View {
        VStack(spacing: 2) {
            Divider().padding(.bottom, 6)
            shortcut("Models", "square.stack.3d.up", "⌥⌘L") { store.panel = .models }.disabled(!store.ready)
            shortcut("Model Studio", "slider.horizontal.3", "⌥⌘M") { store.panel = .studio }
                .disabled(!store.ready)
            shortcut("Memory", "brain", "⇧⌘M") { store.panel = .memory }.disabled(!store.ready)
            shortcut("Settings", "gearshape", "⌘,") { settings() }
            Button {
                store.panel = .status
            } label: {
                HStack(spacing: 10) {
                    Bloom(size: 32, active: store.engine.loading)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.engine.profile.label).font(.system(size: 13, weight: .semibold))
                            .lineLimit(1).truncationMode(.tail)
                        HStack(spacing: 6) {
                            EngineDot(engine: store.engine)
                            Text(store.engine.label).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "waveform.path.ecg").font(.system(size: 15))
                        .foregroundStyle(Color.iris)
                }.padding(10).background(.background.opacity(0.5), in: .rect(cornerRadius: 14))
            }.buttonStyle(SoftButton(radius: 14)).help("Engine status  ⌥⌘I").padding(.top, 7)
        }
    }

    private func shortcut(
        _ title: String, _ icon: String, _ hint: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 15)).frame(width: 18)
                    .foregroundStyle(.secondary)
                Text(title)
                Spacer()
                KeyHint(hint)
            }.padding(.horizontal, 11).frame(height: 33)
        }.buttonStyle(SoftButton())
    }
}

private struct SectionHeading: View {
    let section: HistorySection
    let open: Bool
    let fixed: Bool
    let toggle: () -> Void
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Text(section.id.rawValue)
                Text("\(section.chats.count)").font(.caption.monospacedDigit()).opacity(0.8)
                Spacer()
                if !fixed {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                        .rotationEffect(.degrees(open ? 90 : 0)).opacity(hover || !open ? 1 : 0.5)
                }
            }.foregroundStyle(.secondary).font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 11).frame(height: 27).contentShape(Rectangle())
        }.buttonStyle(.plain).allowsHitTesting(!fixed).padding(.top, 7)
            .onHover { hover = $0 }.animation(reduce ? nil : Motion.touch, value: hover)
            .accessibilityValue(fixed ? "" : open ? "Expanded" : "Collapsed")
    }
}

private struct ChatRow: View {
    let chat: ThreadRecord
    @Environment(Workspace.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("historyPreviews") private var previews = false
    @State private var hover = false
    private var selected: Bool { store.selection == chat.id }
    private var icon: String {
        if chat.pinned { return "pin.fill" }
        guard let turn = chat.turns.last else { return "bubble.left" }
        if !turn.attachments.isEmpty { return "paperclip" }
        return turn.mode == .local ? "bubble.left" : turn.mode.symbol
    }
    var body: some View {
        HStack(spacing: 3) {
            Button {
                store.select(chat.id)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: icon).font(.system(size: 13, weight: .medium))
                        .foregroundStyle(selected || chat.pinned ? Color.iris : .secondary)
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(chat.title).fontWeight(selected ? .medium : .regular)
                        if previews, let last = chat.turns.last {
                            Text(String(last.question.prefix(120))).font(.caption).foregroundStyle(
                                .secondary)
                        }
                    }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(minHeight: 35).padding(.vertical, previews ? 6 : 0).contentShape(Rectangle())
            }.buttonStyle(.plain).help(chat.title).accessibilityAddTraits(selected ? .isSelected : [])
            if store.running == chat.id { ProgressView().controlSize(.mini) }
            Menu {
                options
            } label: {
                Image(systemName: "ellipsis").frame(width: 18, height: 27)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Actions for \(chat.title)")
                .opacity(hover || selected ? 1 : 0)
        }.padding(.horizontal, 10)
            .background(
                selected ? Color.iris.opacity(0.14) : Color.primary.opacity(hover ? 0.055 : 0),
                in: .rect(cornerRadius: 10)
            )
            .onHover { hover = $0 }.contextMenu { options }
            .animation(reduce ? nil : Motion.touch, value: hover)
            .animation(reduce ? nil : Motion.reveal, value: selected)
    }
    @ViewBuilder private var options: some View {
        Button(chat.pinned ? "Unpin" : "Pin", systemImage: "pin") { store.pin(chat.id) }
        Button("Rename…", systemImage: "pencil") { store.renaming = chat.id }
        Button("Export Markdown…", systemImage: "square.and.arrow.up") {
            if let current = store.saved.first(where: { $0.id == chat.id }) { store.export(current) }
        }
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) { store.pendingDelete = chat.id }
            .disabled(store.running == chat.id || store.importing)
    }
}
