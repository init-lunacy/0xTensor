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
    struct Usage: Decodable { var completion_tokens: Int? }
    struct Timings: Decodable {
        var predicted_per_second: Double?
        var predicted_n: Int?
    }
    var choices: [Choice]?
    var activity: String?
    var sources: [Source]?
    var studio: RequestTrace?
    var route: String?
    var recall: Recall?
    var audit: Audit?
    var metrics: Metrics?
    var usage: Usage?
    var timings: Timings?
    var error: Problem?

    func merge(into turn: inout Turn, elapsed: Double) throws {
        if let error { throw AppFailure(error.message ?? "Max Plus stopped responding.") }
        if let studio { turn.studioTrace = studio }
        if let route { turn.routed = route }
        if let recall { turn.recall = recall }
        if let audit { turn.audit = audit }
        if let activity { turn.actions.append(activity) }
        if let sources { turn.sources = sources }
        if let t = metrics?.request_latency?.stream_tokens_per_second ?? timings?.predicted_per_second,
            t > 0
        {
            turn.speed = t
        }
        if let n = usage?.completion_tokens ?? timings?.predicted_n { turn.tokens = n }
        if let d = choices?.first?.delta {
            if let a = d.content, !a.isEmpty {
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
    var localEvidence = false
    var studioSeed: UInt32?
    var studioProfile: Profile?

    func encoded(using vault: Vault) async throws -> Data {
        var messages = [[String: Any]]()
        var total = 0
        for t in turns.filter({ $0.state == .complete }) + [current] {
            try Task.checkCancellation()
            let question = t.id == current.id ? suppliedText ?? t.question : t.question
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
            if t.id != current.id { messages.append(["role": "assistant", "content": t.answer]) }
        }
        var request: [String: Any] = [
            "messages": messages, "stream": true, "stream_options": ["include_usage": true],
            "mode": localEvidence ? "local" : current.mode.rawValue,
        ]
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

    /// Call only on the terminal event. An empty completed generation is a
    /// measured failure. Transport failures and truncated streams still throw.
    static func finish(_ partial: Turn, elapsed: Double, purpose: Purpose) throws -> Turn {
        var turn = partial
        turn.seconds = elapsed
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

    /// The service emits single-line JSON data frames. Commit a reply only on its terminal frame.
    static func generate(
        _ plan: RequestPlan, vault: Vault, root: URL,
        purpose: Purpose = .chat, publish: (@MainActor @Sendable (Turn) -> Void)? = nil
    ) async throws -> Turn {
        var req = URLRequest(url: Loopback.web.appending(path: "v1/chat/completions"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try await plan.encoded(using: vault)
        try Task.checkCancellation()
        try Listener.verify(at: root, runtime: plan.runtime)
        try Task.checkCancellation()
        let start = ProcessInfo.processInfo.systemUptime
        let (stream, response) = try await Loopback.session.bytes(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
            http.mimeType == "text/event-stream"
        else {
            throw AppFailure("Unexpected chat response. Check that Max Plus is running.")
        }
        let task = stream.task
        return try await withTaskCancellationHandler {
            try await consume(
                stream, initial: plan.current, start: start, purpose: purpose, publish: publish)
        } onCancel: {
            task.cancel()
        }
    }

    private static func consume(
        _ stream: URLSession.AsyncBytes, initial: Turn, start: Double,
        purpose: Purpose, publish: (@MainActor @Sendable (Turn) -> Void)?
    ) async throws -> Turn {
        var turn = initial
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
            try event.merge(into: &turn, elapsed: now - start)
            if let publish, now - last > 0.075 || event.activity != nil {
                await publish(turn)
                last = now
            }
        }
        throw AppFailure("Connection interrupted before the answer finished.")
    }
}
