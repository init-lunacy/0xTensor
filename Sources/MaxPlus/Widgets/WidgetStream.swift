import Foundation

/// Replaces only widget fences before MarkdownUI sees the answer. Keeping a single Markdown
/// document preserves tables, lists, links and ordinary code blocks around interactive cards.
struct WidgetStream: Sendable {
    struct Block: Sendable, Identifiable {
        let id: Int  // Opening character offset; stable as subsequent tokens arrive.
        let source: String
        let complete: Bool
        let pendingOpening: Bool
        let interrupted: Bool
        var token: String { "widget-\(id)" }
    }
    let writingCode: Bool
    let markdown: String
    let blocks: [Block]

    init(_ text: String, streaming: Bool) {
        // Prose and tables cannot open a widget or code fence without a marker.
        // Keep the original string instead of copying every line on every update.
        if !text.utf8.contains(0x60) && !text.utf8.contains(0x7e) {
            markdown = text
            blocks = []
            writingCode = false
            return
        }
        var output = ""
        var blocks: [Block] = []
        var active: (fence: Fence, offset: Int, source: String)?
        var ordinary: Fence?
        var offset = 0
        // Preserve line endings and final empty line without splitting every JSON character.
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        func placeholder(_ block: Block) -> String {
            "```max-ui\n\(block.token)\n```\n"
        }
        for (index, raw) in lines.enumerated() {
            let line = String(raw)
            let hasNewline = index < lines.count - 1
            let original = line + (hasNewline ? "\n" : "")
            let fence = Fence(line)
            if let current = active {
                if current.fence.closes(line) {
                    let block = Block(
                        id: current.offset, source: current.source, complete: true,
                        pendingOpening: false, interrupted: false
                    )
                    blocks.append(block)
                    output += placeholder(block)
                    active = nil
                } else if let fence, fence.language == "max-ui" {
                    // A new widget opener recovers from an interrupted previous fence.
                    let block = Block(
                        id: current.offset, source: current.source, complete: false,
                        pendingOpening: false, interrupted: true)
                    blocks.append(block)
                    output += placeholder(block)
                    active = (fence, offset, "")
                } else {
                    active?.source += original
                }
            } else if let current = ordinary {
                output += original
                if current.closes(line) { ordinary = nil }
            } else if let fence, fence.language == "max-ui" {
                active = (fence, offset, "")
            } else if streaming, !hasNewline, Self.possibleOpening(line) {
                // Do not flash `, `` or ```max- while the language tag is arriving.
                let block = Block(
                    id: offset, source: "", complete: false, pendingOpening: true, interrupted: false)
                blocks.append(block)
                output += placeholder(block)
            } else {
                output += original
                if let fence { ordinary = fence }
            }
            offset += original.count
        }
        if let current = active {
            let block = Block(
                id: current.offset, source: current.source, complete: false, pendingOpening: false,
                interrupted: false)
            blocks.append(block)
            output += placeholder(block)
        }
        writingCode = streaming && ordinary != nil
        self.markdown = output
        self.blocks = blocks
    }

    /// A single open listing has no prose to lay out. Fall back to the full document
    /// as soon as a closing marker, widget or ambiguous CommonMark syntax appears.
    static func openListing(_ text: String) -> (code: String, language: String)? {
        guard (text.hasPrefix("```") || text.hasPrefix("~~~")), let end = text.firstIndex(of: "\n"),
              let opening = Fence(String(text[..<end])), opening.count == 3,
              opening.language != "max-ui",
              opening.language.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) })
        else { return nil }
        let body = text[text.index(after: end)...]
        guard !body.isEmpty, !body.utf8.contains(opening.marker == "~" ? 126 : 96), !body.utf8.contains(13) else { return nil }
        return (String(body), opening.language)
    }

    private static func possibleOpening(_ line: String) -> Bool {
        let trimmed = line.drop(while: { $0 == " " })
        guard line.count - trimmed.count <= 3, let marker = trimmed.first,
            marker == "`" || marker == "~"
        else { return false }
        let markers = trimmed.prefix(while: { $0 == marker })
        let rest = trimmed.dropFirst(markers.count)
        if markers.count < 3 { return rest.isEmpty }
        let language = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        return "max-ui".hasPrefix(language)
    }

    struct Fence {
        let marker: Character
        let count: Int
        let language: String
        init?(_ line: String) {
            let trimmed = line.drop(while: { $0 == " " })
            guard line.count - trimmed.count <= 3, let marker = trimmed.first,
                marker == "`" || marker == "~"
            else { return nil }
            let count = trimmed.prefix(while: { $0 == marker }).count
            guard count >= 3 else { return nil }
            let language = trimmed.dropFirst(count).trimmingCharacters(in: .whitespacesAndNewlines)
            guard marker != "`" || !language.contains("`") else { return nil }
            self.marker = marker
            self.count = count
            self.language = language
        }
        func closes(_ line: String) -> Bool {
            guard let other = Fence(line) else { return false }
            return other.marker == marker && other.count >= count && other.language.isEmpty
        }
    }
}
