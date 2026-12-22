import Foundation

/// How replies are written when they will be heard, not read. Describe the voice instead of
/// listing rules: a numbered brief made the model plan its answer out loud in 1 of 8 replies.
enum SpokenStyle {
    static let guide = "(Live voice call. Reply only with the words you'd say aloud, like a warm, sharp friend. "
        + "First a quick reaction or answer of a few words, ending in a period. Then one or two short sentences, "
        + "longer only for a story, steps or detail. Contractions, everyday words, their mood. "
        + "No lists, symbols, praise for the question or offers of more help.)"
}

/// Emit stable clauses without speaking partial tokens, hidden reasoning or code fences.
struct SpokenClauses {
    private var consumed = 0
    private var inCode = false

    // Only the opening sentence can overlap decoding. Preview with a copy so
    // incomplete fragments, markup and length breaks never advance the cursor.
    mutating func opening(_ answer: String) -> String? {
        guard consumed == 0 else { return nil }
        var preview = self
        let prefix = String(answer.prefix(112))
        guard let text = preview.next(prefix, final: false, minimumLength: 2),
              preview.consumed <= 110,
              let end = text.last, ".!?。！？".contains(end),
              !prefix.prefix(preview.consumed).contains(where: { "`<>[]\n".contains($0) }),
              let word = text.split(separator: " ").last else { return nil }
        if end == "." {
            let stem = word.dropLast().lowercased()
            guard stem.count > 1, !stem.contains("."),
                  !["dr","mr","ms","mrs","prof","jr","sr","st","vs","etc","no","fig"].contains(stem)
            else { return nil }
        }
        self = preview
        return text
    }

    /// Later sentences are voiced together, so tone and rhythm carry across them.
    mutating func passage(_ answer: String) -> String? {
        guard var text = next(answer, final: true) else { return nil }
        while true {
            var preview = self
            guard let more = preview.next(answer, final: true), text.count + more.count < 240 else { return text }
            text += " " + more
            self = preview
        }
    }

    mutating func next(_ answer: String, final: Bool, minimumLength: Int = 9) -> String? {
        while consumed < answer.count {
            let rest = answer.dropFirst(consumed)
            var length = 0
            if rest.hasPrefix("```") {
                inCode.toggle()
                consumed += 3
                continue
            }
            for c in rest.prefix(170) {
                if c == "`" { break }
                length += 1
                if c == "\n" || (c.isWhitespace && length >= 110) { break }
                if ".!?。！？".contains(c), length >= minimumLength {
                    let next = rest.dropFirst(length).first
                    if next?.isWhitespace == true || (next == nil && final) { break }
                }
            }
            if length == 0 {
                if !final && rest.count < 3 { return nil }
                consumed += 1
                continue
            }
            if length == rest.count && !final && length < 170 { return nil }
            consumed += length
            if inCode { continue }
            let text = rest.prefix(length).filter { !"*#_~".contains($0) }
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if text.contains(where: { $0.isLetter || $0.isNumber }) { return text }
        }
        return nil
    }
}

/// What one reply has said aloud. The model is told this, not what it had planned to say.
struct SpokenLedger {
    private var lines: [(text: String, samples: Int, measured: Bool)] = []

    mutating func add(_ line: String) { lines.append((line, 0, false)) }
    mutating func rendered(_ samples: Int) {
        guard let last = lines.indices.last else { return }
        lines[last].samples += samples
    }
    mutating func finishLine() {
        if let last = lines.indices.last, lines[last].samples > 0 { lines[last].measured = true }
    }

    /// Whole words only. Lines rendered on the phone have no length here, so use Phonon's usual pace.
    func heard(_ ms: Int) -> (text: String, all: Bool) {
        var left = Double(max(0, ms))
        var parts: [String] = []
        for line in lines {
            let length = line.measured ? Double(line.samples) / 24 : Double(line.text.count) / 0.0155
            // Playback is counted in 240 ms buffers.
            if left + 240 >= length { parts.append(line.text); left = max(0, left - length); continue }
            let words = line.text.split(separator: " ")
            let count = Int(Double(words.count) * left / length)
            if count > 0 { parts.append(words.prefix(count).joined(separator: " ")) }
            return (parts.joined(separator: " "), false)
        }
        return (parts.joined(separator: " "), true)
    }

    /// Context for the turn that follows a cut-off reply, placed before what they said.
    static func note(after turn: Turn?) -> String {
        guard let turn, let heard = turn.heard else { return "" }
        guard !heard.isEmpty else {
            return "(They spoke again before hearing your last reply. Answer both messages together.)\n\n"
        }
        let words = heard.split(whereSeparator: \.isWhitespace).count
        let unheard = turn.answer.split(whereSeparator: \.isWhitespace).dropFirst(words).prefix(80).joined(separator: " ")
        return "(They cut you off after \"\(heard)\" The rest went unheard: \"\(unheard)\" "
            + "Reply to what they say now. Pick the old thought back up only if they ask for it.)\n\n"
    }
}
