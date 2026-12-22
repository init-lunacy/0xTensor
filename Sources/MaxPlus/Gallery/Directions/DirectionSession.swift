#if DEBUG
    import SwiftUI

    /// All examples live in this window. The preview has no connection to Workspace or its services.
    enum ArtDirection: String, CaseIterable {
        case precision = "Precision"
        case dither = "Dither"
        case instrument = "Instrument"
    }

    /// Artwork is independent of the controls. Bloom cannot change a working view's style.
    enum GalleryVariant: String, CaseIterable, Identifiable {
        case precision = "Precision"
        case dither = "Dither"
        case instrument = "Instrument"
        case bloom = "Precision Bloom"

        var workspace: ArtDirection {
            switch self {
            case .precision, .bloom: .precision
            case .dither: .dither
            case .instrument: .instrument
            }
        }
        @MainActor func showsPetals(in session: DirectionSession) -> Bool {
            self == .bloom && session.page == .chat && session.selected == nil
                && session.draft.isEmpty && session.job == nil
        }
        var id: Self { self }
        var letter: String {
            switch self {
            case .precision: "A"
            case .dither: "B"
            case .instrument: "C"
            case .bloom: "D"
            }
        }
        var key: KeyEquivalent {
            switch self {
            case .precision: "1"
            case .dither: "2"
            case .instrument: "3"
            case .bloom: "4"
            }
        }
    }

    struct SampleChat: Identifiable {
        let id = UUID()
        var title: String
        var group: String
        var pinned = false
        var messages: [Message]
        struct Message: Identifiable {
            let id = UUID()
            let question: String
            var answer: String
            var chart = false
            var stopped = false
            var configuration: String?
            var metric = SampleMetric.speed
        }
        init(
            _ title: String, _ question: String, _ answer: String, group: String = "Today",
            pinned: Bool = false, chart: Bool = false
        ) {
            self.title = title
            self.group = group
            self.pinned = pinned
            messages = [.init(question: question, answer: answer, chart: chart)]
        }
        init(title: String) {
            self.title = title
            group = "Today"
            messages = []
        }

        static let question =
            "Chart decode speed across the six M4 runs. Which configuration should I keep?"
        static let answer =
            "Keep run 05. It reached 54.3 tokens per second and passed all 14 checks. Run 06 was a little faster, but it missed two questions."
        static let examples = [
            SampleChat("M4 inference report", question, answer, pinned: true, chart: true),
            SampleChat(
                "Design notes", "Where should we use motion?",
                "Use motion to show a change in state. Let the sidebar select immediately, give the working model a distinct rhythm, and let everything settle when the response arrives.",
                pinned: true),
            SampleChat(
                "A quieter workspace", "How can I simplify my desk setup?",
                "Keep the space directly in front of you clear. Put the display at eye level, take the cables under the desk and keep one light off to the side. Leave enough room for a notebook."
            ),
            SampleChat(
                "Understanding KV cache", "Explain prefix caching in two sentences.",
                "The model saves attention keys and values for the start of a request. When the next request begins with the same tokens, it can reuse that work and process only the new part."
            ),
            SampleChat(
                "Photowalk in Tokyo", "Plan a morning around Kuramae.",
                "Start by the Sumida River in the early light, then head west through the small workshops. Take one lens and look for repeating forms in shutters, signs and ceramics."
            ),
            SampleChat(
                "Writing a Metal kernel", "What should I measure first?",
                "Measure memory bandwidth and execution time with a representative input. Keep a reference result so you can check the output after each change.",
                group: "Yesterday"),
            SampleChat(
                "Modular synthesis", "What is a low-pass gate?",
                "A low-pass gate couples volume and brightness. As a note dies away, the filter closes, which gives plucked sounds a natural decay.",
                group: "Yesterday"),
            SampleChat(
                "Reading list", "Suggest a starting point for generative art.",
                "Try The Nature of Code by Daniel Shiffman. Start with vectors and noise, then build a small sketch that reacts to the pointer.",
                group: "Earlier"),
            SampleChat(
                "Local search architecture", "How should I split a search index?",
                "Start with one index and scope results using metadata. Separate indexes make sense when access boundaries or update schedules diverge.",
                group: "Earlier"),
        ]
    }

    enum SampleMetric: String, CaseIterable {
        case speed = "Decode speed"
        case memory = "Memory"
        case accuracy = "Accuracy"
        func value(_ run: SampleRun) -> Double {
            switch self {
            case .speed: run.rate
            case .memory: run.memory
            case .accuracy: Double(run.score)
            }
        }
        var maximum: Double {
            switch self {
            case .speed: 60
            case .memory: 18
            case .accuracy: 14
            }
        }
        func label(_ run: SampleRun) -> String {
            if self == .accuracy { return "\(run.score)/14" }
            return String(format: "%.1f", value(run))
        }
        var units: String {
            switch self {
            case .speed: "tok/s"
            case .memory: "GiB"
            case .accuracy: "checks"
            }
        }
        static func requested(by text: String) -> Self {
            if text.localizedCaseInsensitiveContains("memory") { return .memory }
            if text.localizedCaseInsensitiveContains("accuracy") { return .accuracy }
            return .speed
        }
        var answer: String {
            switch self {
            case .speed: SampleChat.answer
            case .accuracy:
                "Three of the six runs passed all 14 checks. Runs 02 and 04 each missed one question, and run 06 missed two."
            case .memory:
                "Run 05 used the least memory at 15.5 GiB. That’s 1.2 GiB less than run 01, with all 14 checks still passing."
            }
        }
    }

    struct SampleRun: Identifiable {
        let id: Int
        let rate: Double
        let score: Int
        let memory: Double
        static let all = [
            Self(id: 1, rate: 32.4, score: 14, memory: 16.7),
            Self(id: 2, rate: 38.2, score: 13, memory: 16.3),
            Self(id: 3, rate: 42.8, score: 14, memory: 16.0),
            Self(id: 4, rate: 48.6, score: 13, memory: 15.8),
            Self(id: 5, rate: 54.3, score: 14, memory: 15.5),
            Self(id: 6, rate: 56.1, score: 12, memory: 15.9),
        ]
    }

    @MainActor @Observable final class DirectionSession {
        enum Page: Equatable { case chat, settings }
        enum SettingsTab: String, CaseIterable {
            case general = "General"
            case appearance = "Appearance"
            case engine = "Engine"
            case activity = "Activity"
        }
        enum Operation: Equatable {
            case reply(UUID)
            case load(String)
            case voice
            var category: PresenceCategory {
                switch self {
                case .load: .setup
                default: .chat
                }
            }
            var duration: Double {
                switch self {
                case .reply: 6
                case .load: 5
                case .voice: 4
                }
            }
        }
        struct Job: Identifiable {
            let id = UUID()
            let operation: Operation
        }
        var page = Page.chat
        var tab = SettingsTab.general
        var chats = SampleChat.examples
        var selected: UUID?
        var query = ""
        var drafts: [UUID: String] = [:]
        var newDraft = ""
        private var voiceTarget: UUID?
        var model = "Max Plus"
        var mode = ChatMode.local
        var effort = Effort.auto
        var showStats = true
        var showSuggestions = true
        var showActivity = true
        var showPreviews = false
        var reduced = false
        var dark = true
        var textSize = 15.0
        var expanded = false
        var job: Job?
        var progress = 0.0
        var completion: PresenceActivity?
        var replay = 0
        var railWidth: CGFloat?
        var alertVisible: Bool {
            guard showActivity else { return false }
            switch job?.operation {
            case .reply(let chat): return page != .chat || selected != chat
            case .load, .voice: return true
            case nil: return completion != nil
            }
        }
        var alertTitle: String {
            if completion?.category == .setup && completion?.outcome == .succeeded {
                return "Model ready"
            }
            return label
        }
        var current: SampleChat? { chats.first { $0.id == selected } }
        var draft: String {
            get { selected.map { drafts[$0] ?? "" } ?? newDraft }
            set { if let selected { drafts[selected] = newValue } else { newDraft = newValue } }
        }
        var replying: Bool {
            if case .reply(let id) = job?.operation { return id == selected }
            return false
        }
        var phase: Int { min(3, Int(progress * 4)) }
        var label: String {
            switch job?.operation {
            case .reply: ["Thinking", "Reading six runs", "Checking accuracy", "Building chart"][phase]
            case .load: "Loading model"
            case .voice: "Listening"
            case nil: completion?.label ?? "Ready"
            }
        }

        func select(_ chat: UUID?) {
            expanded = false
            selected = chat
            page = .chat
            query = ""
            replay += 1
        }
        func togglePin(_ id: UUID) {
            if let i = chats.firstIndex(where: { $0.id == id }) { chats[i].pinned.toggle() }
        }
        func demo() {
            if job != nil {
                stop()
                return
            }
            let chat = SampleChat(title: "Decode comparison")
            chats.insert(chat, at: 0)
            select(chat.id)
            draft = SampleChat.question
            send()
        }
        func send() {
            let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !question.isEmpty, job == nil else { return }
            draft = ""
            if selected == nil {
                let chat = SampleChat(title: String(question.prefix(42)))
                chats.insert(chat, at: 0)
                select(chat.id)
            }
            guard let i = chats.firstIndex(where: { $0.id == selected }) else { return }
            chats[i].messages.append(
                .init(
                    question: question, answer: "",
                    configuration: "\(model)  ·  \(effort.label) reasoning  ·  \(mode.label)",
                    metric: SampleMetric.requested(by: question)))
            expanded = false
            start(.reply(chats[i].id))
        }
        func start(_ operation: Operation) {
            guard job == nil else { return }
            completion = nil
            if operation == .voice { voiceTarget = selected }
            progress = 0
            job = Job(operation: operation)
        }

        /// One clock drives the entire preview. A navigation or style change cannot restart the job.
        func advance(id: UUID, fraction: Double) {
            guard let job, job.id == id, fraction.isFinite else { return }
            progress = max(progress, min(1, fraction))
            guard progress >= 1 else { return }
            switch job.operation {
            case .reply(let chat):
                updateLast(chat) { message in
                    message.answer = message.metric.answer
                    message.chart = true
                }
            case .load(let name): model = name
            case .voice:
                if let voiceTarget {
                    let existing = drafts[voiceTarget] ?? ""
                    drafts[voiceTarget] =
                        existing.isEmpty ? SampleChat.question : existing + " " + SampleChat.question
                } else {
                    newDraft += (newDraft.isEmpty ? "" : " ") + SampleChat.question
                }
                self.job = nil
                return
            }
            completion = PresenceActivity(
                id: id, category: job.operation.category, progress: 1, outcome: .succeeded)
            self.job = nil
        }
        func stop() {
            if case .reply(let id) = job?.operation { updateLast(id) { $0.stopped = true } }
            job = nil
            completion = nil
        }
        private func updateLast(_ id: UUID, change: (inout SampleChat.Message) -> Void) {
            guard let i = chats.firstIndex(where: { $0.id == id }),
                let j = chats[i].messages.indices.last
            else { return }
            change(&chats[i].messages[j])
        }
    }

#endif
