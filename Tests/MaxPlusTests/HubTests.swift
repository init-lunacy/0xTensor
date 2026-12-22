import CryptoKit
import Foundation
import Testing

@testable import MaxPlus

@Test func hubValidatesIdentifiersAndLocalPaths() {
    for value in ["owner/name", "mlx-community/Qwen3-4B-4bit", "a.b/c_d"] {
        #expect(HubValidation.identifier(value))
    }
    for value in ["name", "../name", "owner/..", "https://evil.test/x", "a/b/c", "a/b?x", "a/名"] {
        #expect(!HubValidation.identifier(value))
    }
    for value in [
        "model.gguf", "model-00001-of-00002.safetensors", "config.json", "tokenizer.json",
        "tokenizer_config.json", "generation_config.json", "merges.txt", "vocab.json",
        "chat_template.jinja",
        "model.safetensors.index.json", "preprocessor_config.json", "processor_config.json",
    ] {
        #expect(HubValidation.supportedPath(value))
    }
    for value in [
        "../model.gguf", "sub/model.gguf", ".hidden.gguf", "model-00001-of-00002.gguf", "model.py",
        "model.bin", "a%2fconfig.json",
    ] {
        #expect(!HubValidation.supportedPath(value))
    }
}

@Test func hubRestrictsRedirectOriginsAndNeverForwardsToken() async {
    for value in [
        "https://huggingface.co/a", "https://cdn-lfs.huggingface.co/a",
        "https://cas-bridge.xethub.hf.co/a",
    ] {
        #expect(HubValidation.trustedURL(URL(string: value)!, cdn: true))
    }
    for value in [
        "http://huggingface.co/a", "https://huggingface.co:444/a", "https://huggingface.co.evil.test/a",
        "https://evil.test/a", "https://user:secret@huggingface.co/a",
    ] {
        #expect(!HubValidation.trustedURL(URL(string: value)!, cdn: true))
    }
    #expect(!HubValidation.trustedURL(URL(string: "https://cas-bridge.xethub.hf.co/a")!, cdn: false))
    let delegate = HubRedirects(cdn: true)
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    let task = session.dataTask(with: URL(string: "https://huggingface.co/a")!)
    var request = URLRequest(url: URL(string: "https://cas-bridge.xethub.hf.co/a")!)
    request.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
    request.setValue("secret", forHTTPHeaderField: "Cookie")
    let response = HTTPURLResponse(
        url: URL(string: "https://huggingface.co/a")!, statusCode: 302, httpVersion: nil,
        headerFields: nil)!
    let result: URLRequest? = await withCheckedContinuation { continuation in
        delegate.urlSession(
            session, task: task, willPerformHTTPRedirection: response, newRequest: request
        ) { clean in
            continuation.resume(returning: clean)
        }
    }
    #expect(result != nil)
    #expect(result?.value(forHTTPHeaderField: "Authorization") == nil)
    #expect(result?.value(forHTTPHeaderField: "Cookie") == nil)
}

@Test func hubVerifiesSHA256AndGitBlobAndRejectsSymlinks() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("config.json")
    let data = Data("{\"model_type\":\"fixture\"}".utf8)
    try data.write(to: url)
    let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    let gitData = Data("blob \(data.count)\0".utf8) + data
    let blob = Insecure.SHA1.hash(data: gitData).map { String(format: "%02x", $0) }.joined()
    let handle = try HubDisk.open(url, create: false)
    defer { try? handle.close() }
    try HubDisk.verify(handle, file: HubFile(path: "config.json", bytes: Int64(data.count), sha256: sha))
    try HubDisk.verify(
        handle, file: HubFile(path: "config.json", bytes: Int64(data.count), gitBlobSHA1: blob))
    #expect(throws: (any Error).self) {
        try HubDisk.verify(handle, file: HubFile(path: "config.json", bytes: 1, sha256: sha))
    }
    #expect(throws: (any Error).self) {
        try HubDisk.verify(
            handle,
            file: HubFile(
                path: "config.json", bytes: Int64(data.count), sha256: String(repeating: "0", count: 64))
        )
    }
    let link = folder.appendingPathComponent("link.json")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
    #expect(throws: (any Error).self) { try HubDisk.open(link, create: false) }
    #expect(throws: (any Error).self) { try HubDisk.open(url, create: false) }  // Held exclusive lock.
}

@Test func hubRejectsUnpinnedDownloadsBeforeNetwork() async throws {
    let client = HubClient()
    let file = HubFile(path: "config.json", bytes: 10, gitBlobSHA1: String(repeating: "a", count: 40))
    await #expect(throws: (any Error).self) {
        try await client.download(
            file, model: HubModel(id: "owner/name"), folder: URL(fileURLWithPath: "/tmp")
        ) { _ in }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["MAXPLUS_HUB_LIVE_TEST"] == "1"))
func hubLiveCatalogAndPinnedTinyConfig() async throws {
    let client = HubClient()
    let results = try await client.search("sshleifer/tiny-gpt2", sort: "downloads", limit: 3)
    #expect(results.contains(where: { $0.id == "sshleifer/tiny-gpt2" }))
    let detail = try await client.detail("sshleifer/tiny-gpt2")
    #expect(HubValidation.digest(detail.model.revision, count: 40))
    let file = try #require(detail.files.first(where: { $0.path == "config.json" }))
    #expect(file.bytes < 10000)
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
        "hub-live-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let downloaded = try await client.download(file, model: detail.model, folder: folder) { _ in }
    let bytes = try Data(contentsOf: downloaded)
    #expect(bytes.count == file.bytes)
    let config = try JSONSerialization.jsonObject(with: bytes) as? [String: Any]
    #expect(config?["model_type"] as? String == "gpt2")
}

/// Exercises the real streaming delegate and file promotion without reaching the network.
private final class HubRangeFixture: URLProtocol, @unchecked Sendable {
    static let payload = Data("{\"model_type\":\"fixture\"}".utf8)
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let expected = Self.payload.count
        guard request.value(forHTTPHeaderField: "Range") == "bytes=7-" else {
            client?.urlProtocol(self, didFailWithError: HubError.malformedResponse)
            return
        }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: request.url!.path.contains("/short/") ? 200 : 206, httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Range": "bytes 7-\(expected - 1)/\(expected)",
                "Content-Length": String(expected - 7),
            ])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.payload.dropFirst(7))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Test func hubResumesPinnedPartialAndPromotesOnlyVerifiedFile() async throws {
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
        UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let data = HubRangeFixture.payload
    let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    let model = HubModel(id: "owner/model", revision: String(repeating: "a", count: 40))
    let file = HubFile(path: "config.json", bytes: Int64(data.count), sha256: sha)
    let partial = HubDisk.partialURL(file: file, model: model, folder: folder)
    try data.prefix(7).write(to: partial)
    let client = HubClient(sessionFactory: { delegate in
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HubRangeFixture.self]
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return URLSession(configuration: config, delegate: delegate, delegateQueue: queue)
    })
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await client.download(file, model: model, folder: folder) { _ in }
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
    #expect(try Data(contentsOf: partial) == data.prefix(7))
    #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(file.path).path))
    let changed = HubModel(id: "short/model", revision: model.revision)
    let saved = HubDisk.partialURL(file: file, model: changed, folder: folder)
    try data.prefix(7).write(to: saved)
    await #expect(throws: (any Error).self) {
        try await client.download(file, model: changed, folder: folder) { _ in }
    }
    #expect(try Data(contentsOf: saved) == data.prefix(7))
    let result = try await client.download(file, model: model, folder: folder) { _ in }
    #expect(try Data(contentsOf: result) == data)
    #expect(!FileManager.default.fileExists(atPath: partial.path))
    // A second call verifies the completed file rather than starting an invalid Range request.
    #expect(try await client.download(file, model: model, folder: folder) { _ in } == result)
    try FileManager.default.removeItem(at: result)
    try Data(repeating: 0, count: 7).write(to: partial)
    await #expect(throws: (any Error).self) {
        try await client.download(file, model: model, folder: folder) { _ in }
    }
    #expect(!FileManager.default.fileExists(atPath: result.path))
    #expect(!FileManager.default.fileExists(atPath: partial.path))
}
