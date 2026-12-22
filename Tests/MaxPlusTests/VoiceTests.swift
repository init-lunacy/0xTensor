import Foundation
import Testing

@testable import MaxPlus

@Test func voiceEndpointsStayOnNumericLoopback() throws {
    #expect(try VoicePolicy.endpoint("http://127.0.0.1:8880/v1/audio/speech").host == "127.0.0.1")
    #expect(try VoicePolicy.endpoint("http://[::1]:8080/v1/audio/speech").scheme == "http")
    for endpoint in [
        "https://example.com/v1/audio/speech", "http://localhost:8880", "http://127.0.0.1.example.com",
        "http://192.168.1.2", "file:///tmp/audio", "http://user:pass@127.0.0.1",
        "http://127.0.0.1/#remote", "http://127.0.0.1/?key=secret",
    ] {
        #expect(throws: VoiceFailure.self) { try VoicePolicy.endpoint(endpoint) }
    }
}

@Test func voicePressureGuardRejectsExpensiveWork() {
    #expect(!VoicePolicy.permitsLocalModel(pressure: "critical", thermal: "nominal"))
    #expect(!VoicePolicy.permitsLocalModel(pressure: "WARNING", thermal: "nominal"))
    #expect(!VoicePolicy.permitsLocalModel(pressure: "normal", thermal: "serious"))
    #expect(!VoicePolicy.permitsLocalModel(pressure: "normal", thermal: "critical"))
}

@MainActor @Test func nanoUnderWarningKeepsBothCriticalGuards() throws {
    let domain = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let voice = VoiceCenter(defaults: defaults)
    voice.transcription.kind = .nano
    voice.updatePressure(.warning)
    #expect(voice.dictationLimit(pressure: "WARNING", thermal: "nominal") == nil)
    for pressure in ["critical", "HIGH", "urgent"] {
        #expect(voice.dictationLimit(pressure: pressure, thermal: "nominal") != nil)
    }
    #expect(voice.dictationLimit(pressure: "warning", thermal: "serious") != nil)
    #expect(voice.dictationLimit(pressure: "normal", thermal: "critical") != nil)
    voice.updatePressure(.critical)
    #expect(voice.dictationLimit(pressure: "normal", thermal: "nominal") != nil)
    voice.updatePressure(.normal)
    #expect(voice.dictationLimit(pressure: "warning", thermal: "fair") == nil)
    for kind in [TranscriptionPlan.Kind.local, .apple] {
        voice.transcription.kind = kind
        #expect(voice.dictationLimit(pressure: "warning", thermal: nil) != nil)
        voice.updatePressure(.warning)
        #expect(voice.dictationLimit(pressure: "normal", thermal: nil) != nil)
        voice.updatePressure(.normal)
    }
}

@MainActor @Test func voiceStartsIdleAndCancelsWithoutAudioOrAuthorization() throws {
    let suite = "MaxPlus-VoiceTests-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let voice = VoiceCenter(defaults: defaults)
    #expect(!voice.active && !voice.listening && !voice.speaking)
    voice.provider = "local"
    voice.speak("Test", pressure: "critical")
    #expect(!voice.active)
    #expect(voice.issue != nil)
    voice.stop()
    #expect(!voice.active && voice.transcript.isEmpty)
    voice.speed = 1.2
    #expect(defaults.double(forKey: "voice.speed") == 1.2)
}
