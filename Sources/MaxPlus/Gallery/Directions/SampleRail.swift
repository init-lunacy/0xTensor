#if DEBUG
    import SwiftUI

    struct SampleRail: View {
        @Environment(DirectionSession.self) private var session
        @Environment(\.directionStyle) private var s
        @FocusState private var searching: Bool
        private var loading: Bool {
            if case .load = session.job?.operation { return true }
            return false
        }
        private var matches: [SampleChat] {
            session.chats.filter {
                session.query.isEmpty || $0.title.localizedCaseInsensitiveContains(session.query)
            }
        }
        var body: some View {
            @Bindable var session = session
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    if s.instrument {
                        Image(systemName: "waveform").font(.system(size: 15, weight: .bold))
                            .foregroundStyle(s.accent)
                    } else {
                        PrecisionMark(size: s.dither ? 21 : 16)
                    }
                    Text("0xTensor").font(s.font(14, .semibold)).tracking(-0.4)
                    Spacer()
                    Text("PREVIEW").font(.system(size: 9, weight: .medium, design: .monospaced))
                        .tracking(1).foregroundStyle(s.muted)
                }.padding(.horizontal, 9).frame(height: 46)
                LabRow(
                    title: "New chat", icon: "square.and.pencil", hint: "⌘N",
                    selected: session.page == .chat && session.selected == nil
                ) {
                    session.newDraft = ""
                    session.select(nil)
                }.keyboardShortcut("n")
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12))
                    TextField("Search chats", text: $session.query)
                        .focused($searching).textFieldStyle(.plain).font(s.font(12))
                        .onSubmit {
                            if let chat = matches.first {
                                session.select(chat.id)
                                searching = false
                            }
                        }
                        .onExitCommand {
                            session.query = ""
                            searching = false
                        }
                    if !session.query.isEmpty {
                        Button {
                            session.query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }.buttonStyle(.plain).accessibilityLabel("Clear search")
                    } else {
                        Button("⌘K") { searching = true }.font(s.meta).buttonStyle(.plain)
                            .keyboardShortcut("k")
                    }
                }.padding(.horizontal, 9).frame(height: s.row).foregroundStyle(
                    searching ? s.ink : s.muted
                )
                .background(
                    s.surface.opacity(s.instrument ? 0.65 : 0.36), in: .rect(cornerRadius: s.radius)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: s.radius).stroke(searching ? s.accent : s.line)
                }
                .animation(s.touch, value: searching)
                .padding(.top, 2)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(["Pinned", "Today", "Yesterday", "Earlier"], id: \.self) { group in
                            let rows = matches.filter { ($0.pinned ? "Pinned" : $0.group) == group }
                            if !rows.isEmpty {
                                HStack {
                                    Text(s.instrument ? group.uppercased() : group).font(s.section)
                                    if s.instrument {
                                        Spacer()
                                        Text(String(format: "%02d", rows.count)).font(s.meta)
                                    }
                                }.foregroundStyle(s.muted).padding(.horizontal, 10).padding(.top, 15)
                                    .padding(.bottom, 4)
                                ForEach(rows) { chat in
                                    let active = session.job?.operation == .reply(chat.id)
                                    LabRow(
                                        title: chat.title, icon: chat.pinned ? "pin" : nil,
                                        selected: session.page == .chat && session.selected == chat.id,
                                        subtitle: session.showPreviews
                                            ? chat.messages.last?.question : nil,
                                        showsStroke: false,
                                        activity: active
                                            && !(session.page == .chat && session.selected == chat.id)
                                            ? .chat : nil
                                    ) {
                                        session.select(chat.id)
                                    }.contextMenu {
                                        Button(chat.pinned ? "Unpin" : "Pin") {
                                            session.togglePin(chat.id)
                                        }
                                    }
                                }
                            }
                        }
                        if matches.isEmpty {
                            Text("No chats found").font(s.font(12)).foregroundStyle(s.muted).padding(14)
                        }
                    }.padding(.bottom, 10)
                }.scrollIndicators(.hidden)
                LabRule().padding(.bottom, 6)
                LabRow(
                    title: "Settings", icon: "gearshape", hint: "⌘,", selected: session.page == .settings, compact: true
                ) { session.page = .settings }
                .keyboardShortcut(",")
                LabRule().padding(.vertical, 5)
                Button {
                    session.tab = .engine
                    session.page = .settings
                } label: {
                    HStack(spacing: 8) {
                        Circle().fill(loading ? .orange : s.instrument ? s.accent : .green)
                            .frame(width: 6, height: 6)
                        Text(session.model).font(s.font(11, .medium)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(loading ? "Loading" : session.job == nil ? "Ready" : "Active")
                            .foregroundStyle(s.muted).font(s.meta)
                    }.padding(.horizontal, 10).frame(height: 29)
                }.buttonStyle(LabButton()).help("View engine details")
            }.padding(.horizontal, 11).padding(.bottom, 10)
        }
    }
#endif
