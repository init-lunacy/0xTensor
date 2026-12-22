import Foundation
import Testing

@testable import MaxPlus

@Test func documentsRejectTrailingBytesBeyondTheirLimit() throws {
    let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    var data = try JSONEncoder().encode(Profile())
    data.append(Data(repeating: 32, count: 16384 - data.count))
    try data.write(to: url)
    let valid = try StudioFiles.readDocument(url, limit: 16384)
    #expect(try JSONDecoder().decode(Profile.self, from: valid) == Profile())
    try (data + Data([32])).write(to: url)
    #expect(throws: AppFailure.self) { try StudioFiles.readDocument(url, limit: 16384) }
}

@Test func chatPreferencesStayWithinTheSelectedMode() throws {
    let suite = UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    prefs.set(true, forKey: "memory")
    prefs.set(true, forKey: "recall")
    prefs.set(true, forKey: "interactiveAnswers")
    prefs.set("searx", forKey: "searchProvider")
    for mode in ChatMode.allCases {
        for temporary in [false, true] {
            let c = ChatContext(
                turn: Turn(question: "", mode: mode, effort: .auto),
                temporary: temporary, defaults: prefs)
            #expect(c.memory == (mode == .local && !temporary))
            #expect(c.recall == c.memory)
            #expect(c.widgets == (mode == .local))
            #expect(c.search == (mode == .web ? .searx : nil))
        }
    }
    prefs.set(false, forKey: "memory")
    let local = ChatContext(
        turn: Turn(question: "", mode: .local, effort: .auto),
        temporary: false, defaults: prefs)
    #expect(!local.recall)
}

@Test func localServicesKeepIsolatedSessions() {
    let voice = PrivateHTTP.session(loopback: true, request: 45, resource: 90)
    defer { voice.invalidateAndCancel() }
    for session in [Loopback.session, voice] {
        let c = session.configuration
        #expect(!c.httpShouldSetCookies && c.httpCookieStorage == nil)
        #expect(c.urlCache == nil && c.urlCredentialStorage == nil)
        #expect(c.connectionProxyDictionary?["HTTPEnable"] as? Int == 0)
        #expect(c.timeoutIntervalForResource == (session === voice ? 90 : 1800))
    }
}
