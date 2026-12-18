import SwiftUI

struct Transcript: View {
    let thread: ThreadRecord
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var nearBottom = true
    @State private var follow = true
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 30) {
                    ForEach(thread.turns) { turn in
                        Exchange(turn: turn, last: turn.id == thread.turns.last?.id)
                    }
                    Color.clear.frame(height: 2).id("end")
                }.padding(.vertical, 24).frame(maxWidth: 760).padding(.horizontal, 32).frame(
                    maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentSize.height - geo.visibleRect.maxY < 70
            } action: { _, near in
                nearBottom = near
                if near { follow = true }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting || phase == .tracking { follow = false }
            }
            .onChange(of: thread.turns.last?.id) { _, _ in
                follow = true
                proxy.scrollTo("end", anchor: .bottom)
            }
            .onChange(of: thread.turns.last?.answer.utf8.count) { _, _ in
                if follow { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: thread.turns.last?.state) { _, _ in
                if follow { proxy.scrollTo("end", anchor: .bottom) }
            }
            .overlay(alignment: .bottom) {
                if !nearBottom {
                    Glyph("arrow.down", "Jump to latest") {
                        follow = true
                        withAnimation(reduce ? nil : Motion.travel) {
                            proxy.scrollTo("end", anchor: .bottom)
                        }
                    }
                    .background(.regularMaterial, in: Circle()).shadow(radius: 3, y: 1).padding(7)
                }
            }
        }
    }
}

struct Exchange: View {
    @Environment(Workspace.self) private var store
    @AppStorage("showStats") private var showStats = true
    @AppStorage("fontSize") private var fontSize = 15.0
    var turn: Turn
    var last: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var details = false
    private var pending: Bool { turn.state == .sending }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(turn.attachments) { file in
                    Button {
                        store.show(file)
                    } label: {
                        Label(file.name, systemImage: file.pdf ? "doc.richtext" : "photo").lineLimit(1)
                            .padding(10)
                            .background(.quaternary, in: .rect(cornerRadius: 10))
                    }.buttonStyle(.plain)
                }
                if !turn.question.isEmpty {
                    Text(turn.question).font(.system(size: fontSize)).lineSpacing(3).textSelection(
                        .enabled
                    )
                    .padding(.horizontal, 16).padding(.vertical, 12).background(
                        Color.iris.opacity(0.09), in: .rect(cornerRadius: 18))
                }
                HStack(spacing: 0) {
                    if !turn.question.isEmpty {
                        Glyph("doc.on.doc", "Copy question", size: 12) { store.copy(turn.question) }
                    }
                    if !store.temporary {
                        Glyph("pencil", "Edit in a new branch", size: 13) {
                            store.fork(turn, edit: true)
                        }.disabled(store.busy)
                    }
                }.foregroundStyle(.secondary)
            }.frame(maxWidth: 580, alignment: .trailing).frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 54)
            HStack(spacing: 8) {
                Bloom(size: 23, active: pending)
                Text("Max Plus").font(.system(size: 14, weight: .semibold))
                if let route = turn.routed, let effort = Effort(rawValue: route) {
                    Text(turn.effort == .auto ? "Auto · " + effort.label : effort.label).font(.caption)
                        .foregroundStyle(.secondary)
                }
                if turn.mode != .local {
                    Label(turn.mode.label, systemImage: turn.mode.symbol).font(.caption).foregroundStyle(
                        .secondary)
                }
                Spacer()
                if !turn.thought.isEmpty || !turn.actions.isEmpty || turn.recall != nil {
                    Button {
                        withAnimation(reduce ? nil : Motion.reveal) { details.toggle() }
                    } label: {
                        Label(
                            details ? "Hide details" : "Details",
                            systemImage: details ? "chevron.up" : "chevron.down"
                        ).font(.callout)
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            if details { ResponseDetails(turn: turn) }
            if !turn.answer.isEmpty { MarkdownAnswer(text: turn.answer, streaming: pending).equatable() }
            if pending && turn.answer.isEmpty {
                TimelineView(.periodic(from: turn.date, by: 1)) { context in
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(
                            turn.actions.last
                                ?? (turn.thought.isEmpty ? "Preparing response" : "Thinking")
                        ).lineLimit(2)
                        Spacer()
                        Text("\(max(0,Int(context.date.timeIntervalSince(turn.date))))s")
                            .monospacedDigit()
                    }.foregroundStyle(.secondary)
                }
            }
            if let issue = turn.issue {
                Label(
                    issue,
                    systemImage: turn.state == .failed ? "exclamationmark.triangle" : "stop.circle"
                ).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if !turn.sources.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(Array(turn.sources.enumerated()), id: \.offset) { i, s in
                            if let link = s.link {
                                Button {
                                    store.link = link
                                } label: {
                                    Text("\(i+1) · \(link.host ?? "Source")").font(.caption).padding(8)
                                        .background(Color.mist, in: Capsule())
                                }.buttonStyle(.plain).help(
                                    (s.opened == true ? "Opened · " : "Excerpt · ")
                                        + (s.title ?? link.absoluteString))
                            }
                        }
                    }
                }.scrollIndicators(.hidden)
            }
            if !pending { actions }
        }
    }
    private var actions: some View {
        HStack(spacing: 1) {
            if !turn.answer.isEmpty {
                SpeakButton(text: turn.answer)
                Glyph("doc.on.doc", "Copy Markdown", size: 13) { store.copy(turn.answer) }
            }
            if last {
                Glyph(
                    "arrow.clockwise", "Retry using \(store.mode.label) · \(store.effort.label)",
                    size: 14
                ) { store.retry(turn) }.disabled(store.busy || !store.engine.online)
            }
            if turn.state == .complete && !store.temporary {
                Glyph("arrow.triangle.branch", "Branch from here", size: 14) {
                    store.fork(turn, edit: false)
                }.disabled(store.busy)
            }
            Spacer()
            if showStats {
                HStack(spacing: 10) {
                    if let speed = turn.speed { Text(String(format: "%.1f tok/s", speed)) }
                    if let n = turn.tokens { Text("\(n) tokens") }
                    if let seconds = turn.seconds { Text(String(format: "%.2f s", seconds)) }
                }.font(.caption.monospacedDigit()).help(
                    "Last generation rate and tokens • total reply time including tools")
            }
        }.foregroundStyle(.secondary)
    }
}

private struct ResponseDetails: View {
    let turn: Turn
    @Environment(Workspace.self) var store
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let r = turn.recall {
                Text("Memory · \(r.notes ?? 0) notes, \(r.snippets ?? 0) past turns")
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
        }.font(.callout).foregroundStyle(.secondary).textSelection(.enabled).padding(14)
            .frame(maxWidth: .infinity, alignment: .leading).background(
                Color.mist, in: .rect(cornerRadius: 14))
    }
}
