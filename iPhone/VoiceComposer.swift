import SwiftUI

enum DictatedText {
    static func join(_ draft: String, _ words: String) -> String {
        let separator = draft.last?.isWhitespace == false && !words.isEmpty ? " " : ""
        return draft + separator + words
    }

    /// Speech may replace a partial word or an entire phrase. Leave unchanged
    /// characters in place instead of treating each revision as a new line.
    static func split(_ previous: String, _ current: String) -> (String, String) {
        let count = zip(previous, current).prefix { $0 == $1 }.count
        return (String(current.prefix(count)), String(current.dropFirst(count)))
    }
}

private struct Revision: TextAttribute {}

private struct TranscriptInk: TextRenderer {
    var amount: Double
    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                var layer = context
                if run[Revision.self] != nil {
                    layer.opacity = 0.45 + 0.55 * amount
                    layer.translateBy(x: 0, y: 2 * (1 - amount))
                }
                layer.draw(run)
            }
        }
    }
}

private struct LiveTranscript: View {
    @Environment(\.phoneUI) private var ui
    let draft: String
    let words: String
    @State private var previous = ""
    @State private var ink = 1.0

    var body: some View {
        let (stable, revision) = DictatedText.split(previous, words)
        let prefix = DictatedText.join(draft, words)
        let lead = String(prefix.dropLast(words.count))
        let base = Text(verbatim: lead).foregroundColor(.secondary)
        let known = Text(verbatim: stable)
        let newest = Text(verbatim: revision).customAttribute(Revision())
        Group {
            if prefix.isEmpty {
                Text("Audio stays on this iPhone.").foregroundStyle(.secondary)
            } else {
                Text("\(base)\(known)\(newest)").textRenderer(TranscriptInk(amount: ui.reduced ? 1 : ink))
            }
        }
        .font(.body).lineLimit(6).truncationMode(.head)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: words) { old, _ in
            previous = old
            guard !ui.reduced else { return }
            ink = 0
            withAnimation(.easeOut(duration: ui.choices.motion == .brisk ? 0.10 : 0.17)) { ink = 1 }
        }
    }
}

/// Store a short trail of scalar levels in the view, never PCM. The tap only
/// writes the current RMS. Nothing is sampled outside the recording state.
private struct SpeechTrace: View {
    @Environment(\.phoneUI) private var ui
    @Environment(\.scenePhase) private var phase
    let recorder: Dictation
    @State private var levels = Array(repeating: 0.0, count: 43)
    private var moving: Bool { !ui.reduced && phase == .active && recorder.state == .recording }

    var body: some View {
        Canvas { context, size in
            let step = min(size.width / CGFloat(levels.count), size.height / 11)
            let left = (size.width - step * CGFloat(levels.count)) * 0.5
            for (index, amplitude) in levels.enumerated() {
                let height = amplitude * 5
                for row in -5...5 where abs(row) <= Int(ceil(height)) {
                    let strength = min(1, max(0.18, height + 1 - Double(abs(row))))
                    let dot = step * (0.45 + 0.28 * strength)
                    let x = left + (CGFloat(index) + 0.5) * step
                    let y = size.height / 2 + CGFloat(row) * step
                    context.opacity = strength * (0.26 + 0.74 * Double(index + 1) / Double(levels.count))
                    context.fill(Path(ellipseIn: CGRect(x: x - dot/2, y: y - dot/2, width: dot, height: dot)),
                                 with: .color(ui.accent))
                }
            }
        }
        .frame(maxWidth: 168, maxHeight: 42).accessibilityHidden(true)
        .task(id: moving) {
            guard moving else { return }
            var envelope = 0.0
            while !Task.isCancelled {
                let level = recorder.level
                envelope += (level - envelope) * (level > envelope ? 0.78 : 0.36)
                levels.removeFirst()
                levels.append(envelope)
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
        }
    }
}

struct DictationPanel: View {
    @Environment(\.phoneUI) private var ui
    let recorder: Dictation
    let draft: String

    private var title: String {
        switch recorder.state {
        case .preparing: "Preparing speech"
        case .recording: "Listening"
        case .finishing: recorder.localNano ? "Transcribing on iPhone" : recorder.macName == nil ? "Finishing" : "Transcribing on Mac"
        case .idle: ""
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let name = recorder.macName {
                Label(name + (recorder.localNano ? " · iPhone" : " · paired Mac"), systemImage: recorder.localNano ? "iphone" : "macbook").font(.caption).foregroundStyle(.secondary)
                    .padding(.top, 8).padding(.horizontal, 7)

            } else {
                LiveTranscript(draft: "", words: recorder.preview)
                    .padding(.horizontal, 7).padding(.top, 9).padding(.bottom, 3)
            }
            HStack(spacing: 6) {
                Button { recorder.cancel() } label: {
                    Image(systemName: "xmark").font(.body.weight(.medium))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Cancel dictation")
                Text(title).font(.subheadline.weight(.medium)).contentTransition(.opacity)
                    .lineLimit(2).layoutPriority(1)
                Spacer(minLength: 0)
                if recorder.state == .recording && !ui.reduced {
                    SpeechTrace(recorder: recorder).frame(height: 42).transition(.opacity)
                } else {
                    ActivityInk(motif: recorder.state == .recording ? .voice : .loading, width: 48)
                }
                Spacer(minLength: 0)
                Button { recorder.finish() } label: {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 34))
                        .frame(width: 44, height: 44)
                }
                .disabled(recorder.state != .recording)
                .accessibilityLabel("Finish and review")
                .accessibilityHint("Adds the transcript to your draft without sending it.")
            }.buttonStyle(TouchFeedback()).foregroundStyle(ui.accent)
        }
        .animation(ui.motion, value: recorder.state)
        .sensoryFeedback(.start, trigger: recorder.state) { _, next in
            ui.choices.haptics && next == .recording
        }
    }
}
