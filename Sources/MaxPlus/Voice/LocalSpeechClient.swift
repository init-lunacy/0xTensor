import Foundation

struct VoiceFailure: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

enum VoicePolicy {
    static func endpoint(_ text: String) throws -> URL {
        guard let components = URLComponents(string: text), components.scheme == "http",
            let host = components.host, ["127.0.0.1", "[::1]", "::1"].contains(host),
            components.user == nil, components.password == nil, components.fragment == nil,
            components.query == nil, let url = components.url
        else {
            throw VoiceFailure(
                "Use an HTTP loopback address: 127.0.0.1 or [::1]. Remote hosts, credentials and redirects are blocked."
            )
        }
        return url
    }
    /// Only the bounded, single-use Nano helper has a measured cost at warning pressure.
    static func limit(for dictation: TranscriptionPlan.Kind?, system: DispatchSource.MemoryPressureEvent,
                      pressure: String?, thermal: String?) -> String? {
        let heat = ProcessInfo.processInfo.thermalState
        if heat == .serious || heat == .critical || ["serious", "critical"].contains(thermal?.lowercased() ?? "nominal") {
            return "Your Mac is too warm for dictation. Try again once it cools down."
        }
        let engine = pressure?.lowercased() ?? "normal"
        if system.contains(.critical) || ["critical", "high", "urgent"].contains(engine) {
            return "Mac memory pressure is too high for dictation. Free memory and try again."
        }
        if dictation != .nano && (system.contains(.warning) || engine == "warning") {
            return "This provider is paused under memory pressure. Choose Nano in Mac Settings → Voice."
        }
        return nil
    }

    static func permitsLocalModel(pressure: String?, thermal: String?,
                                  system: DispatchSource.MemoryPressureEvent = .normal) -> Bool {
        limit(for: nil, system: system, pressure: pressure, thermal: thermal) == nil
    }
}

enum LocalSpeechClient {
    static func audio(url: URL, text: String, model: String, voice: String, speed: Double) async throws
        -> Data
    {
        let session = PrivateHTTP.session(loopback: true, request: 45, resource: 90)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model, "voice": voice, "input": text, "response_format": "wav",
            "speed": min(1.5, max(0.5, speed)),
        ])
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw VoiceFailure(
                "The local speech server refused the request. Check its endpoint, model and voice.")
        }
        let data = try await PrivateHTTP.read(
            bytes, response: response, limit: 24 * 1024 * 1024,
            overflow: VoiceFailure("Local voice audio exceeded the 24 MB limit."))
        guard !data.isEmpty else { throw VoiceFailure("The local speech server returned empty audio.") }
        return data
    }
}
