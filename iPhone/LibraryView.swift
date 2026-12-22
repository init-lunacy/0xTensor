import SwiftUI

struct LibraryView: View {
    let session: Companion
    @Environment(\.phoneUI) private var ui
    @State private var query = ""
    private var front: PhoneIndex? { session.chats.first { $0.id == session.active } }
    private var matches: [PhoneIndex] {
        session.chats.filter { query.isEmpty ? $0.id != session.active : $0.title.localizedCaseInsensitiveContains(query) }
    }

    @ViewBuilder private func preview(_ chat: PhoneIndex) -> some View {
        if ui.choices.historyPreviews, let line = chat.preview, !line.isEmpty {
            Text(verbatim: line).font(.subheadline).foregroundStyle(.secondary)
                .lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(session.missingDrafts, id: \.self) { id in
                    Button("Recover draft into new chat", systemImage: "doc.badge.plus") { session.recover(id) }
                        .disabled(session.checkingDelivery).padding(.vertical, 6)
                }
                if query.isEmpty {
                    HStack {
                        Text("Chats").font(.largeTitle.weight(.semibold)).tracking(-1.15)
                        Spacer()
                        ModelChip(session: session)
                    }.padding(.top, 8).padding(.bottom, 5)
                }
                if query.isEmpty, let front {
                    Button { session.select(front.id) } label: {
                        VStack(alignment: .leading, spacing: ui.gap + 4) {
                            HStack(spacing: 7) {
                                Label(session.phase == .online ? "Open on Mac" : "Last open on Mac", systemImage: "macbook")
                                    .font(.subheadline.weight(.medium)).foregroundStyle(ui.accent)
                                Text("·").foregroundStyle(.secondary)
                                Text(front.updated, style: .relative).font(.caption).foregroundStyle(.secondary)
                                Spacer(minLength: 40)
                            }
                            HStack(alignment: .bottom, spacing: 16) {
                                Text(verbatim: front.title).lineLimit(3).font(.title3.weight(.semibold))
                                    .tracking(-0.45).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "arrow.up.right").font(.callout.weight(.medium))
                                    .frame(width: 32, height: 32).background(ui.accent.opacity(0.1), in: .circle)
                                    .foregroundStyle(ui.accent)
                            }
                            preview(front)
                        }.padding(ui.inset)
                            .background(alignment: .trailing) {
                                PetalField(ink: ui.accent).frame(width: 117, height: 117).opacity(0.18).offset(x: 30, y: 1)
                            }
                            .background(ui.accent.opacity(0.045), in: .rect(cornerRadius: ui.radius))
                            .clipShape(.rect(cornerRadius: ui.radius))
                            .overlay { RoundedRectangle(cornerRadius: ui.radius).strokeBorder(ui.accent.opacity(0.14)) }
                    }.buttonStyle(TouchFeedback()).padding(.top, 10)
                }
                if !query.isEmpty {
                    group("Results", matches)
                } else {
                    group("Pinned", matches.filter { $0.pinned == true })
                    let recent = matches.filter { $0.pinned != true }
                    group("Today", recent.filter { Calendar.current.isDateInToday($0.updated) })
                    group("Earlier", recent.filter { !Calendar.current.isDateInToday($0.updated) })
                }
                if !query.isEmpty && matches.isEmpty {
                    ContentUnavailableView.search(text: query).padding(.top, 50)
                } else if session.chats.isEmpty && session.recovering {
                    ActivityInk(motif: .loading, width: 48)
                        .frame(maxWidth: .infinity).padding(.top, 56).accessibilityLabel("Loading chats")
                } else if session.chats.isEmpty && session.phase == .online {
                    VStack(spacing: 16) {
                        Bloom(size: 48).foregroundStyle(ui.accent)
                        Text("Start your first chat").font(.title2.bold())
                        Text("Messages you send here also appear on your Mac.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }.padding(.top, 96).frame(maxWidth: .infinity)
                }
            }.padding(.horizontal, ui.inset).padding(.bottom, 18)
        }
        .background(ui.paper)
        .navigationTitle("Chats")
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 7) { Bloom(size: 21); Text("0xTensor").font(.headline).tracking(-0.4) }
            }
            ToolbarItem(placement: .topBarLeading) {
                Button { session.lock() } label: { LockMark().frame(width: 18, height: 18) }
                    .accessibilityLabel("Lock")
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search chats")
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .bottom) {
            HStack {
                if session.phase == .online {
                    Label("Mac connected", systemImage: "lock.shield")
                        .foregroundStyle(ui.muted).font(.footnote)
                        .transition(.opacity)
                }
                Spacer()
                Button { session.select(nil) } label: {
                    Label("New chat", systemImage: "square.and.pencil").font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 17).frame(minHeight: 46).foregroundStyle(ui.paper)
                        .background(ui.accent, in: .capsule)
                }.buttonStyle(TouchFeedback())
            }.padding(.horizontal, ui.inset).padding(.vertical, 9).background(.bar)
                .animation(ui.motion, value: session.phase)
        }
    }

    @ViewBuilder private func group(_ name: String, _ entries: [PhoneIndex]) -> some View {
        if !entries.isEmpty {
            Text(name).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.top, ui.inset + 4).padding(.bottom, 5).accessibilityAddTraits(.isHeader)
            ForEach(entries) { chat in
                Button { session.select(chat.id) } label: {
                    let expanded = ui.choices.historyPreviews && chat.preview?.isEmpty == false
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Image(systemName: chat.pinned == true ? "pin.fill" : "bubble.left")
                                .font(.subheadline).foregroundStyle(.secondary).frame(width: 19)
                            Text(verbatim: chat.title).font(.body.weight(expanded ? .medium : .regular)).lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if session.draftExists(chat.id) {
                                Text("Draft").font(.caption).foregroundStyle(ui.accent)
                            } else {
                                Text(chat.updated, format: Calendar.current.isDateInToday(chat.updated)
                                     ? .dateTime.hour().minute() : .dateTime.month(.abbreviated).day())
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        preview(chat).padding(.leading, 29)
                    }.padding(.vertical, expanded ? ui.gap + 2 : 0)
                        .frame(minHeight: max(44, ui.gap * 2 + 30)).contentShape(Rectangle())
                }.buttonStyle(TouchFeedback())
                if chat.id != entries.last?.id { Divider().padding(.leading, 29) }
            }
        }
    }
}
