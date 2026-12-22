import Foundation
import Testing
@testable import MaxPlus

private func probeResponse(status: Int = 200, type: String = "application/json") -> HTTPURLResponse {
    HTTPURLResponse(url: Loopback.engine.appending(path: "v1/chat/completions"), statusCode: status,
                    httpVersion: "HTTP/1.1", headerFields: ["Content-Type": type])!
}

private func probeBody(content: String = "Ready.", finish: String = "stop", role: String = "assistant",
                       extra: [String: Any] = [:]) throws -> Data {
    var message: [String: Any] = ["role": role, "content": content]
    message.merge(extra) { _, supplied in supplied }
    return try JSONSerialization.data(withJSONObject: [
        "choices": [["index": 0, "message": message, "finish_reason": finish]],
        "usage": ["completion_tokens": 2],
    ])
}

@Test func localProbeUsesOnlyFixedBoundedDirectProviderPayload() throws {
    let request = try ChatClient.localProbeRequest()
    #expect(request.url == Loopback.engine.appending(path: "v1/chat/completions"))
    #expect(request.httpMethod == "POST" && request.timeoutInterval == 45)
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    let data = try #require(request.httpBody)
    let payload = try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    let expected: NSDictionary = [
        "messages": [["role": "user", "content": "Reply with just the word Ready."]],
        "stream": false, "max_tokens": 32, "temperature": 0, "reasoning_effort": "none",
    ]
    #expect(payload == expected)
    #expect(data.count < 1024)
}

@Test func localProbeAcceptsCompletedProviderRepliesAndEmptyToolMetadata() throws {
    try ChatClient.validateLocalProbe(probeBody(), response: probeResponse())
    try ChatClient.validateLocalProbe(probeBody(content: " Ready\n", extra: ["tool_calls": []]),
                                      response: probeResponse(type: "application/json; charset=utf-8"))
    try ChatClient.validateLocalProbe(probeBody(extra: ["reasoning_content": "", "function_call": NSNull()]),
                                      response: probeResponse())
}

@Test func localProbeRejectsErrorsTruncationToolsAndNonAnswers() throws {
    let response = probeResponse()
    var oversized = try probeBody()
    oversized.append(Data(repeating: 32, count: ChatClient.localProbeLimit))
    var providerError = try #require(JSONSerialization.jsonObject(with: probeBody()) as? [String: Any])
    providerError["error"] = ["message": "private fixture detail"]
    let errorBody = try JSONSerialization.data(withJSONObject: providerError)
    for data in [
        try probeBody(content: " \n"), try probeBody(content: "<think>Still thinking"),
        try probeBody(finish: "length"), try probeBody(finish: "tool_calls"),
        try probeBody(role: "user"), try probeBody(content: String(repeating: "a", count: 513)),
        try probeBody(extra: ["tool_calls": [["id": "fixture-tool"]]]),
        try probeBody(extra: ["tool_calls": "malformed"]),
        try probeBody(extra: ["function_call": ["name": "fixture"]]),
        Data("{\"choices\":[]}".utf8), Data("not JSON".utf8),
        Data("{\"error\":{\"message\":\"private fixture detail\"}}".utf8),
        oversized, errorBody,
    ] {
        #expect(throws: AppFailure.self) { try ChatClient.validateLocalProbe(data, response: response) }
    }
    do {
        try ChatClient.validateLocalProbe(errorBody, response: response)
        Issue.record("Provider error was accepted")
    } catch {
        #expect((error as? AppFailure)?.errorDescription == "The candidate did not complete a short local reply.")
    }
    let body = try probeBody()
    for invalid in [probeResponse(status: 429), probeResponse(status: 302), probeResponse(type: "text/event-stream")] {
        #expect(throws: AppFailure.self) { try ChatClient.validateLocalProbe(body, response: invalid) }
    }
}
