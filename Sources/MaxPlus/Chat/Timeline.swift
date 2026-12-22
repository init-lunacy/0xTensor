import SwiftUI

struct Transcript: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(\.chatMotion) private var space
    @State private var position = ScrollPosition()
    let thread: ThreadRecord
    @Environment(\.accessibilityReduceTransparency) private var solid
    @State private var nearBottom = true
    @State private var follow = true

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                ForEach(thread.turns) { turn in
                    Exchange(turn: turn, last: turn.id == thread.turns.last?.id)
                }
            }.padding(.vertical, 24).frame(maxWidth: InterfaceTheme.Layout.columnWidth)
                .padding(.horizontal, 32).frame(maxWidth: .infinity)
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        // Anchor layout changes rather than forcing a second scroll pass for each token.
        .defaultScrollAnchor(follow ? .bottom : nil, for: .sizeChanges)
        .onAppear {
            if let y = space?.scrollOffsets[thread.id] {
                follow = false
                position.scrollTo(y: y)
            }
        }
        .onScrollGeometryChange(for: Bool.self) { geo in
            geo.contentSize.height - geo.visibleRect.maxY < 70
        } action: { _, near in
            nearBottom = near
            if near { follow = true }
        }
        .onScrollPhaseChange { _, phase, context in
            if phase == .interacting || phase == .tracking { follow = false }
            if phase == .idle {
                let geo = context.geometry
                follow = geo.contentSize.height - geo.visibleRect.maxY < 70
                space?.scrollOffsets[thread.id] =
                    follow ? nil : max(0, geo.contentOffset.y + geo.contentInsets.top)
            }
        }
        .onChange(of: thread.turns.last?.id) { _, _ in resume() }
        .overlay(alignment: .bottom) {
            if !nearBottom && !follow {
                Button {
                    withAnimation(ui.motion.travel) { resume() }
                } label: {
                    HStack(spacing: ui.layout.tight) {
                        if thread.turns.last?.state == .sending {
                            MatrixMark(.reading, scale: .compact)
                            Text("Following paused").font(.caption)
                        }
                        Image(systemName: "arrow.down").frame(width: 24, height: 26)
                    }.padding(.horizontal, ui.layout.small)
                }.buttonStyle(SoftButton.pill)
                    .accessibilityLabel("Jump to latest").help("Jump to latest")
                    .background(solid || ui.increasedContrast ? AnyShapeStyle(InterfaceTheme.surface) : AnyShapeStyle(ui.panel), in: Capsule())
                    .overlay { Capsule().stroke(ui.border).allowsHitTesting(false) }.tensorShadow(.floating).padding(7)
                    .transition(ui.motion.slide(from: .bottom))
            }
        }.animation(ui.motion.reveal, value: !nearBottom && !follow)
    }

    private func resume() {
        follow = true
        space?.scrollOffsets[thread.id] = nil
        position.scrollTo(edge: .bottom)
    }
}

struct Exchange: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    @AppStorage("showStats") private var showStats = true
    @AppStorage("fontSize") private var fontSize = 15.0
    @State private var copiedQuestion = 0
    @State private var copiedAnswer = 0
    @State private var hovering = false
    @Environment(\.accessibilityDifferentiateWithoutColor) private var highVisibility
    var turn: Turn
    var last: Bool
    private var details: Binding<Bool> {
        Binding(
            get: { store.expandedActivity.contains(turn.id) },
            set: { show in
                if show {
                    store.expandedActivity.insert(turn.id)
                } else {
                    store.expandedActivity.remove(turn.id)
                }
            })
    }
    private var pending: Bool { turn.state == .sending }
    var body: some View {
        VStack(alignment: .leading, spacing: ui.layout.inset) {
            VStack(alignment: .trailing, spacing: ui.layout.tight) {
                ForEach(turn.attachments) { file in
                    Button {
                        store.show(file)
                    } label: {
                        Label(file.name, systemImage: file.pdf ? "doc.richtext" : "photo").lineLimit(1)
                            .padding(ui.layout.gap)
                            .background(.quaternary, in: .rect(cornerRadius: ui.corner(.row)))
                    }.buttonStyle(.plain)
                }
                if !turn.question.isEmpty {
                    Text(turn.question).font(.system(size: fontSize)).lineSpacing(3).textSelection(
                        .enabled
                    )
                    .padding(.horizontal, ui.layout.section).padding(.vertical, ui.layout.inset)
                    .background(
                        InterfaceTheme.rail, in: .rect(cornerRadius: ui.corner(.bubble))
                    ).copyPulse(copiedQuestion)
                }
                HStack(spacing: 0) {
                    if !turn.question.isEmpty {
                        CopyButton(text: turn.question, title: "Copy question") { copiedQuestion &+= 1 }
                    }
                    if !store.temporary {
                        Glyph("pencil", "Edit in a new branch", size: 13) {
                            store.fork(turn, edit: true)
                        }.disabled(store.busy)
                    }
                }.foregroundStyle(.secondary).opacity(hovering || highVisibility || ui.increasedContrast ? 1 : 0.74)
            }.frame(maxWidth: 580, alignment: .trailing)
                .modifier(SentQuestion(id: turn.id, sent: turn.date, pending: pending))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 54)
            HStack(spacing: ui.layout.small) {
                PrecisionMark(size: 14)
                Text("0xTensor").font(.system(size: ui.type.symbol, weight: .semibold))
                if let route = turn.routed, let effort = Effort(rawValue: route) {
                    Text(turn.effort == .auto ? "Auto · " + effort.label : effort.label).font(.caption)
                        .foregroundStyle(.secondary)
                }
                if turn.mode != .local {
                    Label(turn.mode.label, systemImage: turn.mode.symbol).font(.caption).foregroundStyle(
                        .secondary)
                }
                Spacer()
            }
            ReplyBody(activity: ResponseActivity(turn: turn), expanded: details) {
                ResponseDetails(turn: turn)
            } answer: {
                MarkdownAnswer(text: turn.answer, streaming: pending).equatable().copyPulse(copiedAnswer)
                    #if DEBUG
                    .environment(\.traceOwner, turn.id)
                    .onGeometryChange(for: Bool.self) { $0.size.height > 0 } action: { visible in
                        if visible { TraceSession.shared.mark(.layout, turn.id) }
                    }
                    #endif
            }
            .environment(\.rebuildingReply, store.retrying == turn.id)
            if let issue = turn.issue {
                HStack(alignment: .top, spacing: ui.layout.small) {
                    MatrixMark(.interrupted, scale: .icon)
                    Text(issue).foregroundStyle(.secondary).textSelection(.enabled)
                    if last && !store.engine.online {
                        Button("Engine status") { store.panel = .status }
                    }
                }.accessibilityElement(children: .contain)
                    .transition(ui.motion.reduced ? .identity : .opacity.combined(with: .offset(y: -3)))
            }
            if !turn.sources.isEmpty {
                SourceStrip(sources: turn.sources)
            }
            if !pending {
                actions.opacity(last || hovering || highVisibility || ui.increasedContrast ? 1 : 0.74)
                    .animation(ui.motion.touch, value: hovering)
            }
        }
        .onHover { hovering = $0 }
    }
    private var actions: some View {
        HStack(spacing: 1) {
            if !turn.answer.isEmpty {
                SpeakButton(text: turn.answer)
                CopyButton(text: turn.answer, title: "Copy Markdown") { copiedAnswer &+= 1 }
            }
            if last {
                Glyph(
                    "arrow.clockwise", "Retry using \(store.mode.label) · \(store.effort.label)",
                    size: 14
                ) { store.retry(turn) }.disabled(
                    store.busy || !store.engine.online || store.importing)
            }
            if turn.state == .complete && !store.temporary {
                Glyph("arrow.triangle.branch", "Branch from here", size: 14) {
                    store.fork(turn, edit: false)
                }.disabled(store.busy)
            }
            Spacer()
            if showStats {
                HStack(spacing: ui.layout.gap) {
                    if let speed = turn.speed { Text(String(format: "%.1f tok/s", speed)) }
                    if let n = turn.tokens { Text("\(n) tokens") }
                    if let seconds = turn.seconds { Text(String(format: "%.2f s", seconds)) }
                }.font(ui.type.metricLabel).help(
                    turn.reusedPromptTokens.map { "Reused \($0) prompt tokens · Reply time includes tools" }
                        ?? "Last generation rate and tokens • total reply time including tools")
            }
        }.foregroundStyle(.secondary)
    }
}

private struct ResponseDetails: View {
    @Environment(\.tensorTheme) private var ui
    let turn: Turn
    @Environment(Workspace.self) var store
    var body: some View {
        VStack(alignment: .leading, spacing: ui.layout.small) {
            if turn.steps?.isEmpty != false && turn.actions.isEmpty && turn.thought.isEmpty
                && turn.recall == nil && turn.audit == nil
            {
                Text("Waiting for the model’s first response…")
            }
            if let r = turn.recall {
                Text("Memory · \(r.notes ?? 0) notes, \(r.snippets ?? 0) past turns")
            }
            if let steps = turn.steps, !steps.isEmpty {
                ExecutionHistory(steps: steps, state: turn.state)
            }
            ForEach(Array(turn.actions.enumerated()), id: \.offset) { _, a in
                Label(a, systemImage: "wrench.and.screwdriver")
            }
            if let claim = turn.audit?.claim { Text(claim).bold() }
            ForEach(turn.audit?.matched_passages ?? [], id: \.self) { s in
                Text(s.quote ?? "")
                if let link = s.link { Button(link.host ?? "Source") { store.link = link } }
            }
            if !turn.thought.isEmpty {
                Text("Model thinking").bold()
                ScrollView { Text(turn.thought).frame(maxWidth: .infinity, alignment: .leading) }.frame(
                    maxHeight: 180)
            }
        }.font(.callout).foregroundStyle(.secondary).textSelection(.enabled).padding(ui.layout.padding)
            .frame(maxWidth: .infinity, alignment: .leading).background(
                ui.mist, in: .rect(cornerRadius: ui.corner(.card)))
    }
}
