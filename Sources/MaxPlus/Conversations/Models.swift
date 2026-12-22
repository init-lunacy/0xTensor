import Foundation

enum ChatMode: String, Codable, CaseIterable, Identifiable {
    case local, web, deep, browser
    var id: Self { self }
    var label: String {
        switch self {
        case .local: "Local"
        case .web: "Web"
        case .deep: "Deep research"
        case .browser: "Browser"
        }
    }
    var symbol: String {
        switch self {
        case .local: "desktopcomputer"
        case .web: "globe"
        case .deep: "text.book.closed"
        case .browser: "safari"
        }
    }
    var help: String {
        switch self {
        case .local: "On this Mac • Calculator, Python and SymPy"
        case .web: "Exa receives search terms and public links derived from this message."
        case .deep: "Exa receives multiple searches and URLs. 0xTensor checks passages locally."
        case .browser:
            "Include a public HTTPS link. An isolated browser session visits the site without signing in."
        }
    }
}

enum Effort: String, Codable, CaseIterable, Identifiable {
    case auto, none, low, high, xhigh
    var id: Self { self }
    var label: String {
        switch self {
        case .auto: "Auto"
        case .none: "Off"
        case .low: "Low"
        case .high: "High"
        case .xhigh: "Extra high"
        }
    }
    var icon: String {
        switch self {
        case .auto: "sparkles"
        case .none: "bolt"
        case .low: "gauge.with.dots.needle.33percent"
        case .high: "brain"
        case .xhigh: "brain.head.profile"
        }
    }
}

struct Attachment: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var mime: String
    var bytes: Int
    var pdf: Bool { mime == "application/pdf" }
}

struct Upload: Identifiable, Sendable {
    let file: Attachment
    let data: Data
    var id: UUID { file.id }
}

struct Source: Codable, Hashable, Sendable {
    var url: String
    var title: String?
    var opened: Bool?
    var quote: String?
    var link: URL? {
        guard let link = URL(string: url), ["https", "http"].contains(link.scheme?.lowercased() ?? ""),
            link.user == nil, link.password == nil, link.host != nil
        else { return nil }
        return link
    }
}
struct Audit: Codable, Sendable {
    var claim: String?
    var matched_passages: [Source]?
}
struct Recall: Codable, Sendable {
    var notes: Int?
    var snippets: Int?
}
struct Turn: Identifiable, Codable, Sendable {
    enum State: String, Codable { case sending, complete, stopped, failed }
    var id = UUID()
    var date = Date()
    var question: String
    var attachments: [Attachment] = []
    var mode: ChatMode
    var effort: Effort
    var answer = ""
    var thought = ""
    enum Work: String, Codable, Sendable {
        case thinking, search, reading, code, image, memory, tool
    }
    struct Step: Codable, Sendable {
        let work: Work
        let start: Double
        var duration: Double?
        var failed = false
    }
    var steps: [Step]?
    var work: Work?
    var actions: [String] = []
    var sources: [Source] = []
    var audit: Audit?
    var recall: Recall?
    var routed: String?
    var studioTrace: RequestTrace?
    var speed: Double?
    var tokens: Int?
    var reusedPromptTokens: Int?
    var seconds: Double?
    var firstText: Double?
    var state: State = .sending
    var issue: String?
    /// Set when a spoken reply was cut off: the part that was actually heard.
    var heard: String?
}

struct ThreadRecord: Codable, Identifiable, Sendable {
    var id = UUID()
    var title = "New chat"
    var updated = Date()
    var pinned = false
    var pinOrder: Int?
    var turns: [Turn] = []
    func matches(_ q: String) -> Bool {
        q.isEmpty || title.localizedCaseInsensitiveContains(q)
            || turns.contains {
                $0.question.localizedCaseInsensitiveContains(q)
                    || $0.answer.localizedCaseInsensitiveContains(q)
            }
    }
    var markdown: String {
        "# \(title)\n\n"
            + turns.map { turn in
                let files = turn.attachments.map(\.name).joined(separator: ", ")
                return "## You\n\n" + turn.question + (files.isEmpty ? "" : "\n\nAttachments — " + files)
                    + "\n\n## Max Plus\n\n" + turn.answer
            }.joined(separator: "\n\n---\n\n")
    }
}

struct Library: Codable, Sendable {
    var version = 1
    var chats: [ThreadRecord] = []
    var notes: [String] = []
    var blobIDs: Set<UUID> { Set(chats.flatMap(\.turns).flatMap(\.attachments).map(\.id)) }
    mutating func recover() {
        for i in chats.indices {
            for j in chats[i].turns.indices where chats[i].turns[j].state == .sending {
                chats[i].turns[j].state = .stopped
                chats[i].turns[j].work = nil
                chats[i].turns[j].issue = "Interrupted before completion. Retry to generate a new answer."
            }
        }
    }
}

struct AppFailure: LocalizedError, Sendable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum MemoryPolicy {
    static func mayRecall(_ text: String) -> Bool {
        text.range(
            of:
                #"(?i)password|private key|access.?token|api.?key|secret|passcode|credit card|recovery phrase|bearer |\d{9,}|[\w.+-]+@[\w.-]+\.\w+|[a-zA-Z0-9_-]{32,}"#,
            options: .regularExpression) == nil
    }
    static func explicitNote(_ text: String) -> String? {
        guard mayRecall(text), !text.contains("\n"), !text.contains("http"),
            text.rangeOfCharacter(from: CharacterSet(charactersIn: "?\"“”" + String(UnicodeScalar(96))))
                == nil
        else { return nil }
        for prefix in [
            "remember that ", "remember this: ", "please remember that ", "please remember this: ",
        ] where text.lowercased().hasPrefix(prefix) {
            let note = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if (3...400).contains(note.count) { return note }
        }
        return nil
    }
    static func snippets(in library: Library, omitting id: UUID) -> [String] {
        var result: [String] = []
        for chat in library.chats.sorted(by: { $0.updated > $1.updated }) where chat.id != id {
            for t in chat.turns.reversed() where t.state == .complete && t.mode == .local {
                guard mayRecall(t.question + t.answer), explicitNote(t.question) == nil else { continue }
                result.append(
                    "Earlier question: \(t.question.prefix(520))\nEarlier answer (may be incorrect): \(t.answer.prefix(590))"
                )
                if result.count == 200 { return result }
            }
        }
        return result
    }
}

/// Only numerical measurements and closed identifiers leave the local service.
struct RequestTrace: Codable, Sendable {
    let policy: String
    let concise: Bool
    let effort: String
    var limit: Int?
    var calls = 0
    var toolSeconds = 0.0
    var engineSeconds = 0.0
    var input: Int?
    var cached: Int?
    var generated: Int?
    var reasoning: Int?
    var firstDelta: Double?
    var firstVisible: Double?
    var firstReasoning: Double?
    var longestGap: Double?
    var deltas: Int?
    var allowance: Int?
    var appliedBudgets: Int?
    var forwardedTokens: Int?
    var guided = false
    var shortcut = false
    var valid: Bool {
        Routing(rawValue: policy) != nil && Effort(rawValue: effort) != nil && (0...5).contains(calls)
            && toolSeconds.isFinite && engineSeconds.isFinite && toolSeconds >= 0 && engineSeconds >= 0
            && (firstVisible ?? .infinity) >= (firstDelta ?? 0)
            && (firstReasoning ?? .infinity) >= (firstDelta ?? 0)
            && [input, cached, generated, reasoning, limit, forwardedTokens].compactMap { $0 }.allSatisfy
            {
                (0...10_000_000).contains($0)
            }
            && [firstDelta, firstVisible, firstReasoning, longestGap].compactMap { $0 }.allSatisfy {
                $0.isFinite && $0 >= 0
            }
            && (0...5).contains(appliedBudgets ?? 0) && (0...10_000_000).contains(deltas ?? 0)
            && [50, 100, 150].contains(allowance ?? 100)
    }
}
