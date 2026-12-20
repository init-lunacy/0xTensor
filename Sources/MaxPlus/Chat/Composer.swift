import SwiftUI

struct Composer: View {
    @Environment(Workspace.self) private var store
    @AppStorage("searchProvider") private var providerID = "exa"
    @AppStorage("interactiveAnswers") private var widgets = false
    private var provider: SearchProvider { SearchProvider(rawValue: providerID) ?? .exa }
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var height: CGFloat = 33
    @State private var focused = false
    @Environment(\.colorScheme) private var color
    var body: some View {
        @Bindable var store = store
        let stopResponse: (() -> Void)? = store.busy ? { store.stop() } : nil
        VStack(alignment: .leading, spacing: 10) {
            if store.engine.profile.nativeTextOnly {
                Label("Local text only · MLX-LM", systemImage: "text.bubble").font(.caption).foregroundStyle(.secondary)
            }
            if store.importing { ProgressView(store.catalog.switching ? store.catalog.status : "Preparing files…").controlSize(.small) }
            if !store.draft.uploads.isEmpty { attachments }
            ZStack(alignment: .topLeading) {
                if store.draft.text.isEmpty {
                    Text(
                        store.mode == .browser
                            ? "Paste a public HTTPS link and ask a question" : "Message 0xTensor"
                    )
                    .foregroundStyle(.tertiary).font(.system(size: 16)).padding(.top, 4).padding(
                        .leading, 5
                    ).allowsHitTesting(false)
                }
                PromptEditor(
                    text: $store.draft.text, height: $height, focused: $focused,
                    ticket: store.focusTicket, selection: store.selection, submit: store.send,
                    stopResponse: stopResponse,
                    paste: store.pasteImage, attach: store.attach
                )
                .frame(height: height)
            }.padding(.horizontal, 5)
            HStack(spacing: 6) {
                Glyph("plus", "Attach images or PDFs  ⌘O", size: 17) { store.pick() }
                    .background(Color.mist, in: Circle()).disabled(store.importing || !store.engine.profile.allowsMedia)
                Menu {
                    ForEach(ChatMode.allCases) { mode in
                        Button {
                            store.mode = mode
                        } label: {
                            Label(
                                mode.label, systemImage: store.mode == mode ? "checkmark" : mode.symbol)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if store.mode == .web {
                            Label(provider.label, systemImage: provider.symbol)
                        } else {
                            ModeBadge(mode: store.mode)
                        }
                        Image(systemName: "chevron.down").font(.caption2)
                    }.padding(.horizontal, 9).frame(height: 32).background(
                        store.mode == .local ? Color.clear : Color.iris.opacity(0.1), in: Capsule())
                }
                .menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize().help(store.mode.help)
                .disabled(store.engine.profile.nativeTextOnly)
                Menu {
                    ForEach(Effort.allCases) { e in
                        Button {
                            store.effort = e
                        } label: {
                            Label(e.label, systemImage: store.effort == e ? "checkmark" : e.icon)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Label(store.effort.label, systemImage: store.effort.icon)
                        Image(systemName: "chevron.down").font(.caption2)
                    }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 7).frame(height: 32)
                }
                .menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize().help("Thinking effort")
                Spacer(minLength: 0)
                if store.mode == .local {
                    Glyph(
                        widgets ? "rectangle.3.group.fill" : "rectangle.3.group",
                        widgets
                            ? "Interactive answers enabled · Click to turn off"
                            : "Allow interactive answers", size: 14
                    ) { widgets.toggle() }.foregroundStyle(widgets ? Color.iris : .secondary)
                }
                DictateButton().disabled(store.lab.running)
                if store.busy && store.running != store.selection {
                    Button("View reply") { store.select(store.running) }.buttonStyle(.plain)
                        .foregroundStyle(Color.iris)
                }
                Button {
                    if store.busy { store.stop() } else { store.send() }
                } label: {
                    Image(systemName: store.busy ? "stop.fill" : "arrow.up").font(
                        .system(size: store.busy ? 13 : 17, weight: .bold)
                    ).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(
                            store.busy
                                ? Color(nsColor: .systemIndigo)
                                : store.canSend ? Color.indigo : Color.secondary.opacity(0.32),
                            in: Circle()
                        )
                        .contentTransition(.symbolEffect(.replace))
                }.disabled(!store.busy && !store.canSend).buttonStyle(SoftButton(radius: 17))
                    .accessibilityLabel(store.busy ? "Stop generating" : "Send message")
                    .help(store.busy ? "Stop generating  ⎋" : "Send  ↩︎")
            }
            if store.mode != .local {
                Label(
                    store.mode == .web && provider != .exa
                        ? (provider == .wikipedia
                            ? "Wikipedia receives up to 1,200 characters of this question."
                            : "Local SearXNG can forward your question to its search engines.")
                        : store.mode.help, systemImage: "network"
                ).foregroundStyle(.secondary).font(.caption)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 7).padding(
                        .bottom, 3)
            }
        }
        .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 12)
        .background(
            color == .light ? .white : Color(nsColor: .controlBackgroundColor),
            in: .rect(cornerRadius: 22)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22).stroke(
                focused ? Color.iris.opacity(0.38) : .primary.opacity(0.13), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(color == .light ? 0.065 : 0.2), radius: 14, y: 5)
        .animation(reduce ? nil : Motion.touch, value: focused)
        .animation(reduce ? nil : Motion.reveal, value: store.mode)
        .animation(reduce ? nil : Motion.touch, value: store.canSend)
        .animation(reduce ? nil : Motion.reveal, value: store.draft.uploads.map(\.id))
    }

    private var attachments: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(store.draft.uploads) { u in
                    HStack {
                        Button {
                            store.preview = u
                        } label: {
                            HStack {
                                if u.file.pdf {
                                    Image(systemName: "doc.richtext.fill").foregroundStyle(.red).font(
                                        .title2)
                                } else if let image = NSImage(data: u.data) {
                                    Image(nsImage: image).resizable().scaledToFill().frame(
                                        width: 36, height: 36
                                    ).clipShape(.rect(cornerRadius: 7))
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(u.file.name).lineLimit(1).truncationMode(.middle).frame(
                                        maxWidth: 106, alignment: .leading)
                                    Text(
                                        ByteCountFormatter.string(
                                            fromByteCount: Int64(u.file.bytes), countStyle: .file)
                                    ).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.buttonStyle(.plain)
                        Glyph("xmark", "Remove attachment", size: 11) {
                            store.draft.uploads.removeAll { $0.id == u.id }
                        }
                    }.padding(7).background(Color.mist, in: .rect(cornerRadius: 12))
                }
            }
        }.scrollIndicators(.hidden)
    }
}
