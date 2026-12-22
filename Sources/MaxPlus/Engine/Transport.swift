import Foundation

/// Never follow a redirect from the loopback service or inherit browser state.
enum Loopback {
    static let web = URL(string: "http://127.0.0.1:8863/")!
    static let engine = URL(string: "http://127.0.0.1:8864/")!
    static let session = PrivateHTTP.session(loopback: true, request: 620, resource: 1800)
    static func get(_ url: URL) async throws -> Data {
        let (body, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 4))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw AppFailure("The local server isn't ready.")
        }
        return body
    }
}

struct StreamEvent: Decodable, Sendable {
    struct Choice: Decodable {
        struct Delta: Decodable {
            var content: String?
            var reasoning_content: String?
        }
        var delta: Delta?
        var finish_reason: String?
    }
    struct Problem: Decodable { var message: String? }
    struct Metrics: Decodable {
        struct Latency: Decodable { var stream_tokens_per_second: Double? }
        var request_latency: Latency?
    }
    struct Usage: Decodable {
        struct PromptDetails: Decodable { var cached_tokens: Int? }
        var completion_tokens: Int?
        var prompt_tokens_details: PromptDetails?
    }
    struct Timings: Decodable {
        var predicted_per_second: Double?
        var predicted_n: Int?
    }
    var choices: [Choice]?
    var activity: String?
    var work: String?
    var sources: [Source]?
    var studio: RequestTrace?
    var route: String?
    var recall: Recall?
    var audit: Audit?
    var metrics: Metrics?
    var usage: Usage?
    var timings: Timings?
    var error: Problem?

    private static func retrieval(_ notice: String) -> Turn.Work? {
        if ["Searching Exa · ", "Search · "].contains(where: notice.hasPrefix) { return .search }
        if ["Reading ", "Opening ", "Selecting sources", "Matching passages", "Reviewing evidence"]
            .contains(where: notice.hasPrefix) { return .reading }
        return nil
    }

    func merge(into turn: inout Turn, elapsed: Double, trace: Bool = true) throws {
        if let error { throw AppFailure(error.message ?? "Max Plus stopped responding.") }
        if let studio { turn.studioTrace = studio }
        if let route { turn.routed = route }
        if let recall { turn.recall = recall }
        if let audit { turn.audit = audit }
        if let work { turn.work = Turn.Work(rawValue: work) ?? .thinking }
        // The original 4.0 service only sent human-readable notices for retrieval.
        if let activity, work == nil || work == "thinking" {
            turn.work = Self.retrieval(activity) ?? .thinking
        }
        if trace && (work != nil || activity != nil), let current = turn.work {
            let failed = activity?.hasPrefix("Calculation unavailable") == true
                || activity?.hasPrefix("A search was unavailable") == true
                || activity?.hasPrefix("Page unavailable") == true
            turn.observe(current, at: elapsed, failed: failed)
        }
        if let activity { turn.actions.append(activity) }
        if let sources { turn.sources = sources }
        if let t = metrics?.request_latency?.stream_tokens_per_second ?? timings?.predicted_per_second,
            t > 0
        {
            turn.speed = t
        }
        if let n = usage?.completion_tokens ?? timings?.predicted_n { turn.tokens = n }
        if let count = usage?.prompt_tokens_details?.cached_tokens, count >= 0 {
            turn.reusedPromptTokens = count
        }
        if let d = choices?.first?.delta {
            if d.content?.isEmpty == false || d.reasoning_content?.isEmpty == false {
                turn.work = .thinking
            }
            if trace && d.reasoning_content?.isEmpty == false {
                turn.observe(.thinking, at: elapsed)
            }
            if let a = d.content, !a.isEmpty {
                if trace && turn.firstText == nil { turn.closeStep(at: elapsed) }
                if turn.firstText == nil { turn.firstText = elapsed }
                turn.answer += a
            }
            if let t = d.reasoning_content { turn.thought += t }
        }
    }
}

struct RequestPlan: Sendable {
    let turns: [Turn]
    var current: Turn
    var notes: [String] = []
    var recall: [String] = []
    var temporary: [UUID: Data] = [:]
    var runtime = RuntimeChoice.tuned
    var suppliedText: String?
    /// Instructions for a whole call, attached to its first turn. Repeating them after each
    /// question would change the end of the previous prompt and defeat the engine's cache.
    var guide: String?
    var guided: UUID?
    var publishOpening = false
    var localEvidence = false
    var prefixTicket: String?
    var observePolicy = false
    var studioSeed: UInt32?
    var studioProfile: Profile?

    func encoded(using vault: Vault) async throws -> Data {
        var messages = [[String: Any]]()
        var total = 0
        let included = turns.filter({ $0.state == .complete || $0.heard != nil }) + [current]
        let guided = included.first { $0.id == self.guided }?.id ?? current.id
        for t in included {
            try Task.checkCancellation()
            var question = t.id == current.id ? suppliedText ?? t.question : t.question
            if let guide, t.id == guided { question = guide + "\n\n" + question }
            var q: [String: Any] = ["role": "user", "content": question]
            if !t.attachments.isEmpty {
                var parts: [[String: Any]] =
                    question.isEmpty ? [] : [["type": "text", "text": question]]
                for file in t.attachments {
                    total += file.bytes
                    guard total < 96 << 20 else {
                        throw AppFailure(
                            "The attachments exceed this chat's request limit. Start a new chat with fewer files."
                        )
                    }
                    let data: Data
                    if let cached = temporary[file.id] {
                        data = cached
                    } else {
                        data = try await vault.data(for: file.id)
                    }
                    let uri = "data:\(file.mime);base64," + data.base64EncodedString()
                    if file.pdf {
                        parts.append([
                            "type": "file", "file": ["filename": file.name, "file_data": uri],
                        ])
                    } else {
                        parts.append(["type": "image_url", "image_url": ["url": uri]])
                    }
                }
                q["content"] = parts
            }
            messages.append(q)
            if t.id != current.id { messages.append(["role": "assistant", "content": t.heard.map { $0 + "…" } ?? t.answer]) }
        }
        var request: [String: Any] = [
            "messages": messages, "stream": true, "stream_options": ["include_usage": true],
            "mode": localEvidence ? "local" : current.mode.rawValue,
        ]
        if observePolicy { request["studio_observe"] = true }
        if let studioSeed {
            request["studio_seed"] = studioSeed
            if let studioProfile {
                request["studio_route"] = studioProfile.routing.rawValue
                request["studio_allowance"] = studioProfile.deployment?.allowance ?? 100
                request["studio_concise"] = studioProfile.deployment?.concise == true
            }
        }
        if current.effort != .auto { request["reasoning_effort"] = current.effort.rawValue }
        if current.mode == .local {
            request["memory"] = ["notes": notes, "recent": recall.map { ["text": $0] }] as [String: Any]
        }
        let bytes = try JSONSerialization.data(withJSONObject: request, options: .withoutEscapingSlashes)
        guard bytes.count <= 128 << 20 else {
            throw AppFailure("Message too large. Try a smaller attachment.")
        }
        return bytes
    }
}

enum ChatClient {
    enum Purpose: Sendable { case chat, benchmark }

    static let localProbeLimit = 16 * 1024
    private static let localProbeFailure = AppFailure("The candidate did not complete a short local reply.")

    /// Separate from ordinary chat: no vault, history, router, tools, or publication.
    /// The caller must verify listener/process ownership before and after this probe.
    @MainActor static func verifyLocalReply() async throws {
        try Task.checkCancellation()
        let session = PrivateHTTP.session(loopback: true, request: 45, resource: 45)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: localProbeRequest())
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.mimeType == "application/json" else { throw localProbeFailure }
        let task = bytes.task
        try await withTaskCancellationHandler {
            let data = try await PrivateHTTP.read(bytes, response: response, limit: localProbeLimit,
                                                  overflow: localProbeFailure)
            try validateLocalProbe(data, response: response)
        } onCancel: { task.cancel() }
    }

    /// All supported direct providers accept this shared text-only payload.
    static func localProbeRequest() throws -> URLRequest {
        var request = URLRequest(url: Loopback.engine.appending(path: "v1/chat/completions"), timeoutInterval: 45)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "messages": [["role": "user", "content": "Reply with just the word Ready."]],
            "stream": false, "max_tokens": 32, "temperature": 0, "reasoning_effort": "none",
        ])
        return request
    }

    /// Pure validation, shared with silent fixtures. Never surface provider error text.
    static func validateLocalProbe(_ data: Data, response: URLResponse) throws {
        guard data.count <= localProbeLimit,
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.mimeType == "application/json",
              let result = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              result["error"] == nil || result["error"] is NSNull,
              let choices = result["choices"] as? [[String: Any]], choices.count == 1,
              let choice = choices.first, choice["finish_reason"] as? String == "stop",
              let message = choice["message"] as? [String: Any], message["role"] as? String == "assistant",
              let content = message["content"] as? String, content.utf8.count <= 512,
              hasVisibleAnswer(content),
              message["function_call"] == nil || message["function_call"] is NSNull
        else { throw localProbeFailure }
        if let calls = message["tool_calls"], !(calls is NSNull) {
            guard let calls = calls as? [Any], calls.isEmpty else { throw localProbeFailure }
        }
    }

    /// Call only on the terminal event. An empty completed generation is a
    /// measured failure. Transport failures and truncated streams still throw.
    static func finish(_ partial: Turn, elapsed: Double, purpose: Purpose) throws -> Turn {
        var turn = partial
        turn.closeStep(at: elapsed)
        turn.seconds = elapsed
        turn.work = nil
        if turn.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard purpose == .benchmark else {
                throw AppFailure("No answer came back. Try again or increase thinking.")
            }
            turn.state = .failed
        } else {
            turn.state = .complete
        }
        return turn
    }

    static func run(
        _ request: RequestPlan, search: SearchProvider?, vault: Vault, root: URL,
        publish: @escaping @MainActor @Sendable (Turn) -> Void
    ) async throws -> Turn {
        try Task.checkCancellation()
        var plan = request
        if let provider = search {
            var waiting = plan.current
            let start = ProcessInfo.processInfo.systemUptime
            waiting.work = .search
            waiting.observe(.search, at: 0)
            waiting.actions = ["Searching " + provider.label]
            await publish(waiting)
            try Task.checkCancellation()
            let sources = try await SearchBridge.evidence(provider: provider, question: waiting.question)
            try Task.checkCancellation()
            plan = plan.withEvidence(provider, sources)
            waiting.closeStep(at: ProcessInfo.processInfo.systemUptime - start)
            plan.current.steps = waiting.steps
            plan.current.work = .reading
            await publish(plan.current)
        }
        try Task.checkCancellation()
        return try await generate(plan, vault: vault, root: root, publish: publish)
    }

    /// The service emits single-line JSON data frames. Commit a reply only on its terminal frame.
    static func generate(
        _ plan: RequestPlan, vault: Vault, root: URL,
        purpose: Purpose = .chat, publish: (@MainActor @Sendable (Turn) -> Void)? = nil
    ) async throws -> Turn {
        var req = URLRequest(url: Loopback.web.appending(path: "v1/chat/completions"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if purpose == .chat, publish != nil {
            req.setValue(plan.prefixTicket, forHTTPHeaderField: "X-Tensor-Prefix")
            req.setValue("1", forHTTPHeaderField: "X-Tensor-Activity")
        }
        req.httpBody = try await plan.encoded(using: vault)
        #if DEBUG
        if publish != nil { await TraceSession.shared.mark(.encoding, plan.current.id) }
        #endif
        try Task.checkCancellation()
        try Listener.verify(at: root, runtime: plan.runtime)
        #if DEBUG
        if publish != nil { await TraceSession.shared.mark(.trust, plan.current.id) }
        #endif
        try Task.checkCancellation()
        let start = ProcessInfo.processInfo.systemUptime
        let (stream, response) = try await Loopback.session.bytes(for: req)
        #if DEBUG
        if publish != nil { await TraceSession.shared.mark(.headers, plan.current.id) }
        #endif
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
            http.mimeType == "text/event-stream"
        else {
            throw AppFailure("Unexpected chat response. Check that Max Plus is running.")
        }
        let task = stream.task
        return try await withTaskCancellationHandler {
            try await consume(
                stream, initial: plan.current, start: start, purpose: purpose,
                publishOpening: plan.publishOpening, observePolicy: plan.observePolicy, publish: publish)
        } onCancel: {
            task.cancel()
        }
    }

    /// A hidden chart fence or thinking tag cannot count as the first readable word.
    static func hasVisibleAnswer(_ text: String) -> Bool {
        let prefix = text.drop(while: { $0.isWhitespace })
        guard !prefix.isEmpty else { return false }
        for marker in ["```max-ui", "~~~max-ui", "<think>", "<|"] {
            if marker.hasPrefix(prefix) || prefix.hasPrefix(marker) { return false }
        }
        return true
    }

    private static func consume(
        _ stream: URLSession.AsyncBytes, initial: Turn, start: Double,
        purpose: Purpose, publishOpening: Bool, observePolicy: Bool, publish: (@MainActor @Sendable (Turn) -> Void)?
    ) async throws -> Turn {
        var turn = initial
        var awaitingOpening = publishOpening
        var last = 0.0
        let decoder = JSONDecoder()
        for try await line in stream.lines where line.hasPrefix("data:") {
            try Task.checkCancellation()
            let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            let now = ProcessInfo.processInfo.systemUptime
            if data == "[DONE]" {
                return try finish(turn, elapsed: now - start, purpose: purpose)
            }
            let event = try decoder.decode(StreamEvent.self, from: Data(data.utf8))
            let previous = turn.work
            let waitingForText = turn.firstText == nil
            try event.merge(into: &turn, elapsed: now - start, trace: publish != nil && purpose == .chat)
            if observePolicy, waitingForText, turn.firstText != nil, !hasVisibleAnswer(turn.answer) {
                turn.firstText = nil
            }
            #if DEBUG
            if waitingForText, turn.firstText != nil, publish != nil {
                await TraceSession.shared.mark(.first, turn.id)
            }
            #endif
            // Give live speech one early publication without changing ordinary chat cadence.
            var opening = false
            if awaitingOpening, !turn.answer.isEmpty {
                var preview = SpokenClauses()
                opening = preview.opening(turn.answer) != nil
                awaitingOpening = !opening && turn.answer.utf8.count < 448
            }
            if let publish, opening || (waitingForText && turn.firstText != nil) || now - last > 0.075
                || event.activity != nil || previous != turn.work {
                await publish(turn)
                last = now
            }
        }
        throw AppFailure("Connection interrupted before the answer finished.")
    }
}
