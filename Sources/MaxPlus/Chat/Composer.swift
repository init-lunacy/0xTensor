import SwiftUI

struct Composer: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    @AppStorage("searchProvider") private var providerID = "exa"
    @AppStorage("interactiveAnswers") private var widgets = false
    private var provider: SearchProvider { SearchProvider(rawValue: providerID) ?? .exa }
    @State private var height: CGFloat = 33
    @State private var focused = false
    @State private var calling = false
    var body: some View {
        @Bindable var store = store
        let stopResponse: (() -> Void)? = store.busy ? { store.stop() } : nil
        VStack(alignment: .leading, spacing: ui.layout.gap) {
            if store.engine.profile.nativeTextOnly {
                Label("Local text only · MLX-LM", systemImage: "text.bubble").font(.caption)
                    .foregroundStyle(.secondary)
            }
            if store.importing {
                HStack(spacing: ui.layout.small) {
                    MatrixMark(.loading, scale: .compact)
                    Text(store.catalog.switching ? store.catalog.status : "Preparing files…")
                        .font(ui.type.annotation).foregroundStyle(.secondary).contentTransition(.opacity)
                }.animation(ui.motion.reveal, value: store.catalog.status)
            }
            if !store.draft.uploads.isEmpty { attachments }
            ZStack(alignment: .topLeading) {
                // Keep the hint in the same coordinate space during a first-send relocation.
                Text(store.mode == .browser
                     ? "Paste a public HTTPS link and ask a question" : "Message 0xTensor")
                    .foregroundStyle(.tertiary).font(.system(size: ui.type.input))
                    .padding(.top, 4).padding(.leading, 5)
                    .opacity(store.draft.text.isEmpty ? 1 : 0)
                    .animation(nil, value: store.draft.text.isEmpty)
                    .accessibilityHidden(!store.draft.text.isEmpty).allowsHitTesting(false)
                PromptEditor(
                    text: $store.draft.text, height: $height, focused: $focused,
                    ticket: store.focusTicket, selection: store.selection, submit: store.send,
                    stopResponse: stopResponse,
                    paste: store.pasteImage, attach: store.attach
                )
                .frame(height: height)
            }.padding(.horizontal, 5)
            HStack(spacing: ui.layout.tight) {
                Glyph("plus", "Attach images or PDFs  ⌘O", size: 14) { store.pick() }
                    .shortcutPulse("⌘O").disabled(store.importing || !store.engine.profile.allowsMedia)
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
                    }.padding(.horizontal, 9).frame(height: ui.layout.menu).background(
                        store.mode == .local ? Color.clear : ui.accent.opacity(0.1),
                        in: .rect(cornerRadius: ui.corner(.control)))
                }
                .composerMenu().help(store.mode.help)
                .disabled(store.engine.profile.nativeTextOnly)
                EffortControl(selection: $store.effort)
                Spacer(minLength: 0)
                if store.mode == .local {
                    Glyph(
                        widgets ? "rectangle.3.group.fill" : "rectangle.3.group",
                        widgets
                            ? "Interactive answers enabled · Click to turn off"
                            : "Allow interactive answers", size: 14
                    ) { widgets.toggle() }.foregroundStyle(widgets ? ui.accent : .secondary)
                }
                VoiceActivity(voice: store.voice)
                if store.phone.connected && store.phoneControls.handoff && store.phoneControls.dictation && !store.temporary {
                    Glyph(store.microphoneTicket == nil ? "iphone" : "mic.badge.xmark",
                          store.microphoneTicket == nil ? "Dictate with iPhone" : "Cancel iPhone request", size: 14) {
                        store.requestMicrophone()
                    }
                }
                DictateButton()
                Glyph("waveform.circle.fill", "Live voice · Nano", size: 17) { calling = true }
                    .disabled(store.busy || store.voice.active || !store.readyForModel)
                    .sheet(isPresented: $calling) {
                        LivePanel(transport: store, model: store.engineStatus.model, binding: store.phoneModelID,
                                  route: store.voice.transcription.plan.identifier, thread: store.selection,
                                  last: store.current?.turns.last?.id, temporary: store.temporary, tint: ui.accent) { id in
                            if let id, !store.locked, store.selection == nil { store.select(id) }
                        }
                    }
                    .onChange(of: store.locked) { if store.locked { calling = false } }
                if store.busy && store.running != store.selection {
                    Button("View reply") { store.select(store.running) }.buttonStyle(.plain)
                        .foregroundStyle(ui.accent)
                }
                SendButton(busy: store.busy, canSend: store.canSend) {
                    if store.busy { store.stop() } else { store.send() }
                }.animation(ui.motion.touch, value: store.canSend)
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
        .padding(.horizontal, ui.layout.padding).padding(.top, ui.layout.inset).padding(
            .bottom, ui.layout.padding
        )
        .composerSurface(focused: focused)
        .animation(ui.motion.reveal, value: store.mode)
        .animation(ui.motion.reveal, value: store.draft.uploads.map(\.id))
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
                                    ).clipShape(.rect(cornerRadius: ui.corner(.thumbnail)))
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
                    }.padding(7).tensorSurface(.inset, fill: ui.mist)
                        .transition(
                            ui.motion.reduced
                                ? .identity
                                : .scale(scale: 0.88, anchor: .bottomLeading)
                                    .combined(with: .offset(y: 6)).combined(with: .opacity))
                }
            }
        }.scrollIndicators(.hidden)
    }
}
