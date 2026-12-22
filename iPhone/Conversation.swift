import SwiftUI

struct Conversation: View {
    let session: Companion
    @Binding var settings: Bool
    @Environment(\.phoneUI) private var ui
    @State private var following = true
    #if DEBUG && targetEnvironment(simulator)
    @State private var calling = CommandLine.arguments.contains("--call-screen")
    #else
    @State private var calling = false
    #endif
    @State private var editingLocally = false
    @State private var scanning = false
    @State private var document = false
    @State private var nearEnd = true
    @FocusState private var focus: Bool
    private var last: PhoneTurn? { session.turns.last }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2 * ui.gap) {
                    if session.turns.isEmpty {
                        if session.loadingHistory {
                            ActivityInk(motif: .reading).frame(maxWidth: .infinity).accessibilityLabel("Opening chat")
                        } else if !session.sending {
                            empty
                        }
                    }
                    ForEach(session.turns) { turn in
                        Exchange(turn: turn)
                    }
                    if session.sending {
                        Prompt(text: session.draft)
                        ActivityInk(motif: .loading).accessibilityLabel("Sending")
                    }
                    Color.clear.frame(height: 1).id("end")
                }.padding(ui.inset)
            }
            .background(ui.paper)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(following && ui.choices.follow ? .bottom : nil, for: .sizeChanges)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height - geometry.visibleRect.maxY < 65
            } action: { _, close in
                nearEnd = close
                if close { following = true }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { following = false }
                if phase == .idle && nearEnd { following = true }
            }
            .onChange(of: session.loadingHistory) { _, loading in
                if !loading { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: last?.id) { _, _ in
                if following { proxy.scrollTo("end", anchor: .bottom) }
            }
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .bottom) {
                if !nearEnd {
                    Button("Jump to latest", systemImage: "arrow.down") {
                        following = true
                        withAnimation(ui.motion) { proxy.scrollTo("end", anchor: .bottom) }
                    }.font(.footnote.weight(.medium)).padding(12).background(.regularMaterial, in: .capsule)
                        .padding(.bottom, 8).transition(.opacity)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Composer(session: session, focus: $focus) {
                    following = true
                    session.send()
                    focus = false
                    withAnimation(ui.motion) { proxy.scrollTo("end", anchor: .bottom) }
                }
            }
        }
        .animation(ui.motion, value: nearEnd)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 2) {
                    Text(verbatim: session.current?.title ?? session.turns.first?.question ?? "New chat")
                        .font(.subheadline.weight(.semibold)).lineLimit(1).frame(maxWidth: 210)
                    HStack(spacing: 4) {
                        if session.phase == .online {
                            LockMark().frame(width: 10, height: 10).accessibilityHidden(true)
                        }
                        Text(session.modelName).lineLimit(1)
                    }.font(.caption2).foregroundStyle(.secondary)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if session.phase == .online, session.controls?.liveVoice == true, let model = session.controls?.current,
                   let route = session.speechRoute {
                    Button("Live voice", systemImage: "waveform.circle.fill") {
                        focus = false
                        calling = true
                    }
                    .disabled(session.loadingHistory || session.sending || session.filesOnly || session.dictation.active || session.switching)
                    .sheet(isPresented: $calling) {
                        LivePanel(transport: session, model: model.name, binding: model.id, route: route.id,
                                  thread: session.thread, last: last?.id, temporary: false, tint: ui.accent) { _ in }
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Conversation", systemImage: "ellipsis") {
                    if session.controls?.assistance == true {
                        Button("Local edits", systemImage: "text.badge.checkmark") { editingLocally = true }
                            .disabled(session.draft.isEmpty || session.dictation.active || session.sending)
                    }
                    if session.hasOriginal { Button("Append original draft") { session.restoreOriginal() } }
                    if session.phase == .online && !session.sending && !session.dictation.active {
                        if session.controls?.camera == true {
                            Button("Look with camera", systemImage: "camera") { document = false; scanning = true }
                        }
                        if session.controls?.documents == true {
                            Button("Scan document", systemImage: "doc.viewfinder") { document = true; scanning = true }
                        }
                    }
                    if session.controls?.draftHandoff == true {
                        Button("Offer draft to Mac", systemImage: "doc.on.doc") { session.offerDraft() }
                            .disabled(session.draft.isEmpty || session.sending || session.dictation.active || session.phase != .online)
                    }
                    Button("Continue on Mac", systemImage: "macbook") { session.offer() }
                        .disabled(session.phase != .online || session.thread == nil || session.sending || session.loadingHistory || !session.allowsHandoff || session.switching)
                    Button("Settings", systemImage: "slider.horizontal.3") { settings = true }
                    Button("Lock", systemImage: "lock") { session.lock() }.disabled(session.sending)
                }
            }
        }
        .overlay(alignment: .top) {
            if session.offered {
                Label("Ready to open on Mac", systemImage: "checkmark.circle")
                    .font(.footnote.weight(.medium)).padding(12).background(.regularMaterial, in: .capsule)
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: $editingLocally) {
            LocalAssistant(session: session, original: session.draft, source: session.thread)
        }
        .fullScreenCover(isPresented: $scanning) { ScanInput(session: session, document: document) }
        .animation(ui.motion, value: session.offered)
        .sensoryFeedback(.success, trigger: last?.state) { old, new in
            ui.choices.haptics && old == "sending" && new == "complete"
        }
    }

    private var empty: some View {
        VStack(spacing: ui.gap) {
            PetalField(ink: ui.accent).frame(width: 96, height: 96).padding(.bottom, 6)
            Text("What’s on your mind?").font(.title2.bold()).tracking(-0.6)
            Text(session.phase == .online
                 ? "Using " + session.modelName + " on your Mac."
                 : "Keep writing here. Reconnect to send.")
                .font(.subheadline).foregroundStyle(ui.muted).multilineTextAlignment(.center)
            if !focus && session.draft.isEmpty && !session.dictation.active {
                VStack(alignment: .leading, spacing: 8) {
                    starter("Compare two options", icon: "rectangle.split.2x1", text: "Help me compare ")
                    starter("Explore a chart", icon: "chart.xyaxis.line", text: "Build an interactive chart using this data: ")
                    starter("Explain some code", icon: "chevron.left.forwardslash.chevron.right", text: "Explain this code step by step:\n")
                }.padding(.top, ui.inset).transition(.opacity)
            }
        }.frame(maxWidth: .infinity).padding(.top, 48).animation(ui.motion, value: focus)
    }

    private func starter(_ title: String, icon: String, text: String) -> some View {
        Button {
            session.draft = text
            focus = true
        } label: {
            Label(title, systemImage: icon).font(.subheadline).padding(.horizontal, 16)
                .frame(minHeight: 44).phoneSurface(ui)
        }.buttonStyle(TouchFeedback())
    }
}

private struct Prompt: View {
    @Environment(\.phoneUI) private var ui
    let text: String
    var body: some View {
        Text(verbatim: text).font(ui.type).padding(.horizontal, 14).padding(.vertical, 11)
            .background(ui.accent.opacity(0.075), in: .rect(cornerRadius: ui.radius))
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 28)
    }
}

private struct Exchange: View {
    @Environment(\.phoneUI) private var ui
    let turn: PhoneTurn
    private var active: Bool { turn.state == "sending" }
    private var motif: MatrixMotif {
        if turn.answer.isEmpty { return turn.work.flatMap(MatrixMotif.init(rawValue:)) ?? .thinking }
        let tail = turn.answer.suffix(160)
        if tail.contains("max-ui") { return .chart }
        return turn.work == "code" ? .code : .reading
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ui.gap + 4) {
            Prompt(text: turn.question)
            HStack(spacing: 7) {
                Bloom(size: 19).foregroundStyle(ui.accent)
                Text("0xTensor").font(.subheadline.weight(.semibold)).tracking(-0.3)
                if active {
                    ActivityInk(motif: motif, width: 44)
                    if turn.answer.isEmpty {
                        Text((turn.work ?? "thinking").capitalized).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if ui.choices.stats, let speed = turn.speed, speed > 0 {
                    Text(String(format: "%.1f t/s", speed)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.frame(minHeight: 25)
            if !turn.answer.isEmpty {
                AnswerReader(text: turn.answer, streaming: active).equatable()
                    .modifier(StreamReveal(active: active && !ui.reduced))
                    .transition(.opacity)
            }
            if !active {
                HStack(spacing: 12) {
                    if !turn.answer.isEmpty { LocalCopy(text: turn.answer, title: "Copy answer") }
                    if turn.state == "failed" { Label("Check this reply on Mac", systemImage: "exclamationmark.circle") }
                    if turn.state == "stopped" { Label("Stopped", systemImage: "stop.circle") }
                }.font(.footnote).foregroundStyle(.secondary).transition(.opacity)
            }
        }
        .animation(ui.motion, value: turn.answer.isEmpty)
        .animation(ui.motion, value: active)
    }
}

private struct Composer: View {
    @Environment(\.phoneUI) private var ui
    @Environment(PhonePreferences.self) private var preferences
    @Bindable var session: Companion
    let focus: FocusState<Bool>.Binding
    let submit: () -> Void
    @State private var selection: TextSelection?
    @State private var restoreFocus = false
    @State private var choosingSpeech = false
    @State private var received = false

    var body: some View {
        VStack(spacing: 5) {
            if session.filesOnly {
                Label("Continue this chat with files on your Mac.", systemImage: "paperclip")
                    .font(.footnote).foregroundStyle(.secondary).padding()
            } else {
                if let fragment = session.unfinished, !session.dictation.active {
                    HStack {
                        Text(verbatim: fragment).lineLimit(2)
                        Button("Insert") { session.keepPartial() }
                        Menu("More", systemImage: "ellipsis.circle") {
                            Button("Discard interrupted text", role: .destructive) { session.discardPartial() }
                        }.labelStyle(.iconOnly)
                    }.font(.footnote).padding(.horizontal)
                }
                if session.dictation.canRetry, session.dictation.macRoute != nil,
                   (session.phase == .online || session.dictation.localNano), session.dictation.state == .finishing {
                    Button("Retry transcription") { session.retryUpload() }
                }
                if let error = session.dictation.issue {
                    Button { if !session.dictation.canRetry { session.dictation.issue = nil } } label: {
                        HStack {
                            Text(error).multilineTextAlignment(.leading)
                            if !session.dictation.canRetry { Image(systemName: "xmark.circle").accessibilityLabel("Dismiss") }
                        }.font(.footnote)
                    }
                }
                if session.switching {
                    HStack { ActivityInk(motif: .loading, width: 40); Text("Checking model on Mac…") }.font(.footnote)
                } else if session.phase == .online && session.controls?.canSend == false && !session.busy {
                    Text(session.controls?.current == nil ? "Choose an allowed model to send." : "Sending is unavailable on the Mac.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if session.draft.utf8.count > 8000 {
                    Text("Message too long. Shorten it to 8,000 bytes.").font(.caption).foregroundStyle(.red)
                }
                VStack(spacing: 1) {
                    if session.dictation.active {
                        editor
                        DictationPanel(recorder: session.dictation, draft: session.draft)
                            .transition(ui.reduced ? .identity : .opacity.combined(with: .offset(y: 3)))
                    } else {
                        controls
                    }
                }.padding(.horizontal, 9).padding(.vertical, 3).phoneSurface(ui)
                    .overlay {
                        RoundedRectangle(cornerRadius: ui.radius)
                            .strokeBorder(ui.accent.opacity(received ? 0.55 : session.dictation.active ? 0.24 : 0),
                                          lineWidth: 1.2).allowsHitTesting(false)
                    }
                    .shadow(color: .black.opacity(0.052), radius: 8, y: 2)
            }
        }.padding(.horizontal, 12).padding(.vertical, 7).background(ui.paper)
            .animation(ui.motion, value: session.dictation.active)
            .onChange(of: session.dictation.active) { _, active in
                if !active {
                    if restoreFocus && session.reading && session.phase == .online { focus.wrappedValue = true }
                    restoreFocus = false
                }
            }
            .sensoryFeedback(.success, trigger: session.dictationCommits) { _, _ in ui.choices.haptics }
            .onChange(of: session.dictationCommits) { _, _ in
                guard !ui.reduced else { return }
                withAnimation(ui.motion) { received = true } completion: {
                    withAnimation(.easeOut(duration: 0.35)) { received = false }
                }
            }
    }

    private func beginSpeech() {
        restoreFocus = focus.wrappedValue
        focus.wrappedValue = false
        var prefix: String?
        if case .selection(let range) = selection?.indices, let caret = range.lowerBound.samePosition(in: session.draft),
           caret <= session.draft.endIndex {
            prefix = String(session.draft[..<caret])
        }
        session.dictate(prefix: prefix)
    }

    private var editor: some View {
        TextField(session.busy ? "Mac is responding…" : "Message 0xTensor", text: $session.draft, selection: $selection, axis: .vertical)
            .lineLimit(1...6).focused(focus).autocorrectionDisabled()
            .disabled(session.sending)
            .padding(.horizontal, 7).padding(.top, 9).padding(.bottom, 3)
    }

    @ViewBuilder private var controls: some View {
        @Bindable var preferences = preferences
        editor
        HStack(spacing: 5) {
            ModelChip(session: session, compact: true)
            EffortChip(session: session).layoutPriority(1)
            Spacer(minLength: 0)
            Button {
                preferences.values.cards.toggle()
            } label: {
                Image(systemName: ui.choices.cards && session.allowsCards ? "chart.bar.fill" : "chart.bar")
                    .foregroundStyle(ui.choices.cards && session.allowsCards ? ui.accent : .secondary)
                    .frame(width: 36, height: 44).contentShape(Rectangle())
            }.disabled(!session.allowsCards)
            .accessibilityLabel("Interactive answers")
            .accessibilityValue(ui.choices.cards && session.allowsCards ? "On" : "Off")
            if session.allowsMic {
                Button {
                    if session.chooseSpeech { choosingSpeech = true }
                    else { beginSpeech() }
                } label: {
                    Image(systemName: session.useMacSpeech ? "mic.badge.plus" : "mic").font(.body.weight(.medium))
                        .frame(width: 38, height: 44).contentShape(Rectangle())
                }.accessibilityLabel(session.useMacSpeech ? "Dictate on paired Mac" : "Dictate")
                    .disabled(session.loadingHistory)
                    .confirmationDialog("Where should dictation run?", isPresented: $choosingSpeech,
                                        titleVisibility: .visible) {
                        if let route = session.speechRoute {
                            Button("Mac · " + route.name) {
                                preferences.values.speechChoice = route.id
                                beginSpeech()
                            }
                        }
                        if session.offersAutomatic {
                            Button("Automatic · Nano on iPhone or paired Mac") {
                                preferences.values.speechChoice = "automaticNano"
                                beginSpeech()
                            }
                        }
                        if PhoneNano.installed {
                            Button("This iPhone · Nano") {
                                preferences.values.speechChoice = "nano"
                                beginSpeech()
                            }
                        }
                        Button("This iPhone · Apple") {
                            preferences.values.speechChoice = "phone"
                            beginSpeech()
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(session.speechRoute == nil ? "Your previous Mac provider is unavailable. You can still use on-device Apple speech." :
                            "Mac mode sends recorded audio to your paired Mac over encrypted Wi-Fi after you finish. iPhone mode keeps it here. Change this anytime in Settings → Dictation.")
                    }
            }
            if session.canStop {
                Button("Stop", systemImage: "stop.circle.fill") { session.stop() }
                    .font(.system(size: 34)).labelStyle(.iconOnly).frame(width: 44, height: 44)
            } else {
                Button("Send", systemImage: "arrow.up.circle.fill", action: submit)
                    .font(.system(size: 34)).labelStyle(.iconOnly).frame(width: 44, height: 44)
                    .disabled(!session.canSend)
            }
        }.buttonStyle(TouchFeedback()).animation(ui.motion, value: session.canStop)
    }
}
