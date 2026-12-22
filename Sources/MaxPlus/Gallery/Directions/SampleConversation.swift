#if DEBUG
    import SwiftUI

    struct SampleConversation: View {
        let variant: GalleryVariant
        @Environment(DirectionSession.self) private var session
        @Environment(\.directionStyle) private var s
        var body: some View {
            VStack(spacing: 0) {
                if let chat = session.current {
                    SampleTranscript(chat: chat).id(chat.id)
                } else {
                    Spacer(minLength: 2)
                    VStack(alignment: s.instrument ? .leading : .center, spacing: 14) {
                        if s.instrument {
                            HStack {
                                Text("01   /   LOCAL SESSION")
                                Spacer()
                                Text("M4   •   METAL").foregroundStyle(s.accent)
                            }.font(s.meta).tracking(1.4)
                            LabRule()
                        }
                        if variant == .bloom {
                            PrecisionBloom(textured: variant.showsPetals(in: session))
                                .id(session.replay)
                        } else {
                            DirectionArtwork().id("\(s.direction)-\(session.replay)")
                        }
                        if s.instrument { LabRule() }
                        Text(s.instrument ? "New session" : "What’s on your mind?")
                            .font(s.font(s.instrument ? 23 : 28, s.dither ? .medium : .semibold))
                            .tracking(s.instrument ? -1.3 : -0.85)
                    }.padding(.bottom, s.instrument ? 17 : 24)
                }
                SampleComposer()
                if session.selected == nil {
                    if session.showSuggestions {
                        Starters().padding(.top, 14)
                    }
                    Spacer(minLength: 4)
                }
                Text("Sample workspace  ·  Send any prompt to preview a sample reply")
                    .font(.system(size: 10.5)).foregroundStyle(s.muted).padding(.vertical, 13)
            }.frame(maxWidth: s.instrument ? 666 : 680).padding(.horizontal, 36)
        }
    }

    private struct Starters: View {
        @Environment(DirectionSession.self) private var session
        @Environment(\.directionStyle) private var s
        private let hints = [
            ("chart.xyaxis.line", "Plot speed", SampleChat.question),
            ("memorychip", "Compare memory", "How much memory did each run use?"),
            ("checkmark.seal", "Check accuracy", "Did every run pass the accuracy check?"),
        ]
        var body: some View {
            let visible = session.draft.isEmpty && session.job == nil
            HStack(spacing: s.instrument ? 18 : 9) {
                ForEach(hints.indices, id: \.self) { i in
                    let hint = hints[i]
                    Button {
                        session.draft = hint.2
                    } label: {
                        HStack(spacing: 6) {
                            if s.instrument {
                                Text("0\(i+1)").font(s.meta).foregroundStyle(s.accent)
                            } else {
                                Image(systemName: hint.0).font(.system(size: 11)).foregroundStyle(
                                    s.dither ? s.accent : s.muted)
                            }
                            Text(hint.1).font(s.font(12))
                        }.padding(.horizontal, 9).frame(height: 27)
                            .overlay {
                                if !s.instrument {
                                    RoundedRectangle(cornerRadius: s.radius).stroke(s.line)
                                }
                            }
                    }.buttonStyle(LabButton())
                        .modifier(
                            ResolveMask(
                                fraction: visible ? 1 : 0,
                                pixels: !s.reduced && (s.dither || s.direction == .precision))
                        )
                        .offset(y: visible || s.reduced || s.dither ? 0 : -3)
                        .animation(s.settle?.delay(Double(visible ? i : 2 - i) * 0.025), value: visible)
                }
            }.allowsHitTesting(visible).disabled(!visible).accessibilityHidden(!visible)
        }
    }

    private struct SampleComposer: View {
        @Environment(DirectionSession.self) private var session
        @Environment(\.directionStyle) private var s
        @FocusState private var focused: Bool
        var body: some View {
            @Bindable var session = session
            let busy = session.job != nil
            let voice = session.job?.operation == .voice
            let enabled = !session.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let shape = RoundedRectangle(cornerRadius: s.instrument ? 4 : s.dither ? 15 : 10)
            VStack(alignment: .leading, spacing: s.instrument ? 8 : 14) {
                HStack(spacing: 7) {
                    if s.instrument { Text("›").foregroundStyle(s.accent).font(s.font(20, .medium)) }
                    if voice {
                        MatrixMark(.voice, value: 0.55)
                        Text("Sample voice input").font(s.font(12)).foregroundStyle(s.muted)
                        Spacer()
                    } else {
                        TextField("Message \(session.model)", text: $session.draft, axis: .vertical)
                            .textFieldStyle(.plain).lineLimit(1...4).focused($focused)
                            .font(.system(size: 15)).onKeyPress(keys: [.return], phases: .down) { key in
                                guard !key.modifiers.contains(.shift) else { return .ignored }
                                session.send()
                                return .handled
                            }
                    }
                }.frame(minHeight: 25).padding(.horizontal, 3)
                if s.instrument { LabRule() }
                HStack(spacing: 12) {
                    Menu {
                        ForEach(ChatMode.allCases) { mode in
                            Button(mode.label, systemImage: mode.symbol) { session.mode = mode }
                        }
                    } label: {
                        menuLabel(session.mode.label, session.mode.symbol)
                    }.labMenu()
                    Menu {
                        ForEach(Effort.allCases) { effort in
                            Button(effort.label, systemImage: effort.icon) { session.effort = effort }
                        }
                    } label: {
                        menuLabel(session.effort.label, session.effort.icon)
                    }.labMenu()
                    Spacer()
                    if busy && !session.replying && !voice {
                        Text(session.label).font(s.meta).foregroundStyle(s.muted)
                    }
                    LabGlyph(voice ? "waveform" : "mic", "Simulate voice input") {
                        if voice { session.stop() } else { session.start(.voice) }
                    }.disabled(busy && !voice)
                    Button {
                        if busy { session.stop() } else { session.send() }
                    } label: {
                        HStack(spacing: 6) {
                            if s.instrument { Text(busy ? "STOP" : "SEND").font(s.meta) }
                            Image(systemName: busy ? "stop.fill" : "arrow.up").font(
                                .system(size: busy ? 11 : 15, weight: .semibold)
                            )
                            .modifier(DotSwap(state: busy))
                        }.frame(width: s.instrument ? 72 : 29, height: 29)
                    }.buttonStyle(LabButton(solid: true)).disabled(!busy && !enabled)
                        .accessibilityLabel(busy ? "Stop simulation" : "Send sample").help(
                            busy ? "Stop simulation" : "Send sample  ↩")
                }
            }.padding(12).background(s.surface, in: shape)
                .overlay {
                    shape.stroke(focused ? s.accent.opacity(0.75) : s.ink.opacity(0.18), lineWidth: 1)
                }
                .shadow(
                    color: s.dither
                        ? s.accent.opacity(focused ? 0.13 : 0.045)
                        : .black.opacity(s.instrument ? 0 : 0.045), radius: 14, y: 3
                )
                .animation(s.touch, value: focused)
                .onChange(of: session.draft.isEmpty) { _, empty in if !empty { focused = true } }
        }
        private func menuLabel(_ text: String, _ symbol: String) -> some View {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(s.instrument ? text.uppercased() : text)
                Image(systemName: "chevron.down").font(.system(size: 8))
            }.font(s.font(11.5, .medium)).padding(.horizontal, 3).frame(height: 26)
        }
    }

    private struct SampleTranscript: View {
        @Environment(DirectionSession.self) var session
        let chat: SampleChat
        var body: some View {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        ForEach(chat.messages) { message in
                            SampleExchange(message: message).id(message.id)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }.padding(.vertical, 18)
                }.scrollIndicators(.hidden)
                    .onChange(of: chat.messages.count, initial: true) { _, _ in
                        if chat.messages.count > 1 { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                    .onChange(of: session.replying) { _, running in
                        if !running { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                    .onChange(of: session.phase) { _, phase in
                        if session.replying && phase == 2 { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
            }
        }
    }

    private struct SampleExchange: View {
        @Environment(DirectionSession.self) var session
        @Environment(\.directionStyle) var s
        @State private var details = false
        let message: SampleChat.Message
        private var showsStatus: Bool {
            s.direction == .precision && message.configuration != nil && !message.stopped
        }
        private var demoStage: ReplyStage {
            if !message.answer.isEmpty {
                return ReplyStage(title: "4 activities", motif: .success, active: false)
            }
            let marks: [MatrixMotif] = [.thinking, .reading, .tool, .chart]
            return ReplyStage(title: session.label, motif: marks[session.phase], active: true)
        }
        @ViewBuilder private var answerHeader: some View {
            HStack {
                if s.instrument {
                    Image(systemName: "waveform").foregroundStyle(s.accent)
                } else {
                    PrecisionMark(size: s.dither ? 18 : 14).foregroundStyle(s.accent)
                }
                Text("0xTensor").font(s.font(13, .semibold))
                Spacer()
                Button {
                    withAnimation(s.settle) { details.toggle() }
                } label: {
                    Label("Details", systemImage: details ? "chevron.up" : "chevron.down").font(
                        s.font(11)
                    ).foregroundStyle(s.muted)
                }.buttonStyle(.plain)
            }
            if details {
                Text(message.configuration ?? "Example conversation  ·  Local")
                    .font(s.meta).foregroundStyle(s.muted)
            }
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Spacer(minLength: 50)
                    Text(message.question).font(.system(size: session.textSize))
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(
                            s.dither ? s.accent.opacity(0.1) : s.rail,
                            in: .rect(cornerRadius: s.instrument ? 3 : 11))
                }
                if showsStatus {
                    ReplyStatus(stage: demoStage, expanded: $details) {
                        Text("\(Int(6 * (message.answer.isEmpty ? session.progress : 1)))s")
                            .monospacedDigit()
                    }
                    if details {
                        Text(
                            message.configuration
                                ?? "Comparing throughput, memory and 14 protected checks."
                        )
                        .font(s.meta).foregroundStyle(s.muted)
                    }
                }
                if message.stopped {
                    Label("Stopped", systemImage: "stop.circle").foregroundStyle(s.muted)
                } else if message.answer.isEmpty {
                    if !showsStatus {
                        Button {
                            withAnimation(s.settle) { session.expanded.toggle() }
                        } label: {
                            HStack {
                                WorkSignal().frame(width: 44, height: 15)
                                Text(session.label).font(s.font(13, .medium))
                                Image(systemName: "chevron.right").font(.caption2).rotationEffect(
                                    .degrees(session.expanded ? 90 : 0))
                            }.foregroundStyle(s.accent).padding(.vertical, 5)
                        }.buttonStyle(.plain)
                        if session.expanded {
                            Text("Comparing throughput, memory and 14 protected checks.").font(
                                s.font(12)
                            )
                            .foregroundStyle(s.muted)
                        }
                        if session.phase >= 2 {
                            RunChart(
                                count: session.phase == 2 ? 2 : 4, preview: true, metric: message.metric)
                        } else {
                            ActivityStudy(progress: session.progress)
                        }
                    }
                } else {
                    if !showsStatus { answerHeader }
                    Text(message.answer).font(.system(size: session.textSize)).lineSpacing(4)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    if message.chart { RunChart(count: SampleRun.all.count, metric: message.metric) }
                    if session.showStats {
                        HStack(spacing: 12) {
                            Text("54.3 tok/s")
                            Text("0.38 s first token")
                            Spacer()
                            if message.chart {
                                Button("Replay") {
                                    session.draft = message.question
                                    session.send()
                                }.buttonStyle(.plain)
                                    .disabled(session.job != nil || !session.draft.isEmpty).help(
                                        "Replay this sample question")
                            }
                        }.font(s.meta).foregroundStyle(s.muted)
                    }
                }
            }
        }
    }

#endif
