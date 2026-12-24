import CryptoKit
import Foundation
import Observation

/// Providers get a single bounded, headerless PCM16 buffer, never a chat or a file path.
protocol TranscriptionProvider: Sendable {
    func transcript(_ pcm: Data) async throws -> String
}

struct TranscriptionPlan: Equatable, Sendable {
    enum Kind: String, CaseIterable {
        case nano = "Cohere Transcribe 2 Nano"
        case apple = "Apple on this Mac"
        case local = "Local API"
    }
    let kind: Kind
    let mode, language, endpoint, model: String

    var identifier: String {
        let fields = [kind.rawValue, mode, language, endpoint, model]
        return SHA256.hash(data: Data(fields.joined(separator: "\u{0}").utf8))
            .prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    var backend: (any TranscriptionProvider)? {
        switch kind {
        case .nano: return NanoProvider(mode: mode, language: language)
        case .local:
            guard let url = try? VoicePolicy.endpoint(endpoint), url.port != nil,
                  !url.path.isEmpty, (1...160).contains(model.utf8.count),
                  !model.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            else { return nil }
            return LocalTranscriptionAPI(url: url, model: model, language: language)
        case .apple: return nil // Apple recognition owns a live microphone session.
        }
    }
}

@Observable @MainActor final class TranscriptionService {
    private let defaults: UserDefaults
    private(set) var runningKind: TranscriptionPlan.Kind?
    var running: Bool { runningKind != nil }
    @ObservationIgnored private var job: Task<String, Error>?
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private(set) var prepared = false
    @ObservationIgnored private var preparedAt: ContinuousClock.Instant?

    // Retain the completed task, never a decoder or recording. A first turn arriving during
    // setup joins it instead of starting a second helper. macOS can discard the compiled model
    // later, and rebuilding it takes about 25 seconds, so an old preparation is repeated.
    func prepareNano(using prepare: @escaping @Sendable () async throws -> Void = NanoProvider.prepare) {
        let stale = preparedAt.map { !prepared || $0.duration(to: .now) > .seconds(300) } ?? false
        guard kind == .nano, !running, !holding, preparation == nil || stale else { return }
        preparedAt = nil
        preparation = Task(priority: .utility) {
            // A missed warm-up must never disable ordinary transcription.
            if !Task.isCancelled { prepared = (try? await prepare()) != nil }
            preparedAt = .now
        }
    }

    @ObservationIgnored private var holding = false
    /// False while a call's recognizer is still loading.
    @ObservationIgnored private(set) var ready = false
    /// Keep the recognizer loaded while a call is open.
    func hold() {
        guard kind == .nano, !holding else { return }
        holding = true
        ready = false
        Task {
            await preparation?.value
            guard holding else { return }
            await NanoResident.shared.open(mode: plan.mode, language: plan.language)
            await NanoResident.shared.warm()
            ready = holding
            if !holding { await NanoResident.shared.close() }
        }
    }
    func release() {
        guard holding else { return }
        holding = false
        Task { if !holding { await NanoResident.shared.close() } }
    }

    func cancel() {
        release()
        preparation?.cancel()
        job?.cancel()
    }

    var kind: TranscriptionPlan.Kind {
        didSet {
            if kind != .nano { preparation?.cancel() }
            defaults.set(kind.rawValue, forKey: "asr.engine")
        }
    }
    var clean: Bool { didSet { defaults.set(clean, forKey: "asr.clean") } }
    var language: String { didSet { defaults.set(language, forKey: "asr.language") } }
    var endpoint: String { didSet { defaults.set(endpoint, forKey: "asr.url") } }
    var model: String { didSet { defaults.set(model, forKey: "asr.model") } }
    static let languages = ["auto", "en", "ar", "de", "el", "es", "fr", "it", "ja", "ko", "nl", "pl", "pt", "vi", "zh"]

    init(_ defaults: UserDefaults) {
        self.defaults = defaults
        kind = TranscriptionPlan.Kind(rawValue: defaults.string(forKey: "asr.engine") ?? "")
            ?? (NanoProvider.installed ? .nano : .apple)
        clean = defaults.bool(forKey: "asr.clean")
        language = defaults.string(forKey: "asr.language").flatMap { Self.languages.contains($0) ? $0 : nil } ?? "en"
        endpoint = defaults.string(forKey: "asr.url") ?? "http://127.0.0.1:8080/v1/audio/transcriptions"
        model = defaults.string(forKey: "asr.model") ?? "whisper-1"
    }

    var plan: TranscriptionPlan {
        TranscriptionPlan(kind: kind, mode: clean && kind == .nano ? "clean" : "verbatim",
                          language: language, endpoint: kind == .local ? endpoint : "",
                          model: kind == .local ? model : "")
    }

    func transcribe(_ pcm: Data, using snapshot: TranscriptionPlan) async throws -> String {
        // A withdrawn recording holds the recognizer until its decoder exits. Wait for it
        // instead of refusing the next phrase.
        while let job, job.isCancelled {
            _ = await job.result
            await Task.yield()
        }
        try Task.checkCancellation()
        guard !running else { throw VoiceFailure("Still transcribing the last recording. Try again in a moment.") }
        guard SpeechPCM.permits(pcm.count), plan == snapshot, let backend = snapshot.backend else {
            throw VoiceFailure("Check the transcription provider in Settings → Voice.")
        }
        let warmup = snapshot.kind == .nano ? preparation : nil
        let task = Task {
            await warmup?.value
            try Task.checkCancellation()
            guard plan == snapshot else { throw CancellationError() }
            return try await backend.transcript(pcm).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        runningKind = snapshot.kind
        job = task
        defer { runningKind = nil; job = nil }
        let text = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
            warmup?.cancel()
        }
        guard !task.isCancelled else { throw CancellationError() }
        try Task.checkCancellation()
        guard plan == snapshot, !text.isEmpty, text.utf8.count <= 32768 else {
            throw VoiceFailure("No usable transcript. Check the selected language and try again.")
        }
        return text
    }
}

struct LocalTranscriptionAPI: TranscriptionProvider {
    let url: URL
    let model, language: String

    func request(_ pcm: Data) throws -> URLRequest {
        guard SpeechPCM.permits(pcm.count), try VoicePolicy.endpoint(url.absoluteString) == url else {
            throw VoiceFailure("Use a local transcription endpoint.")
        }
        let boundary = "Tensor-\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("model", model)
        field("response_format", "json")
        if language != "auto" { field("language", language) }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        func number<T: FixedWidthInteger>(_ n: T) {
            withUnsafeBytes(of: n.littleEndian) { body.append(contentsOf: $0) }
        }
        body.append(Data("RIFF".utf8))
        number(UInt32(pcm.count + 36))
        body.append(Data("WAVEfmt ".utf8))
        number(UInt32(16)); number(UInt16(1)); number(UInt16(1))
        number(UInt32(16000)); number(UInt32(32000)); number(UInt16(2)); number(UInt16(16))
        body.append(Data("data".utf8))
        number(UInt32(pcm.count))
        body.append(pcm)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return request
    }

    func transcript(_ pcm: Data) async throws -> String {
        struct Reply: Decodable { let text: String }
        let session = PrivateHTTP.session(loopback: true, request: 45, resource: 70)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request(pcm))
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw VoiceFailure("Local transcription failed. Check the server and model name.")
        }
        let data = try await PrivateHTTP.read(bytes, response: response, limit: 128 << 10,
                                              overflow: VoiceFailure("Transcript response too large."))
        return try JSONDecoder().decode(Reply.self, from: data).text
    }
}
