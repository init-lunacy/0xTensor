import Foundation

struct HubClient: Sendable {
    private let token: String?
    let sessionFactory: @Sendable (any URLSessionDelegate) -> URLSession
    init(
        token: String? = nil,
        sessionFactory: @escaping @Sendable (any URLSessionDelegate) -> URLSession = {
            HubNetworking.session(delegate: $0)
        }
    ) {
        self.token = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sessionFactory = sessionFactory
    }

    func search(_ query: String, sort: String, limit: Int) async throws -> [HubModel] {
        guard query.count <= 256,
            ["downloads", "likes", "lastModified", "trendingScore"].contains(sort),
            (1...100).contains(limit)
        else { throw HubError.malformedResponse }
        var url = URLComponents(string: "https://huggingface.co/api/models")!
        url.queryItems = [
            URLQueryItem(name: "search", value: query), URLQueryItem(name: "sort", value: sort),
            URLQueryItem(name: "direction", value: "-1"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "full", value: "true"),
        ]
        let data = try await data(url.url!, limit: 4 * 1024 * 1024)
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
            rows.count <= 100
        else {
            throw HubError.malformedResponse
        }
        return rows.compactMap(Self.model)
    }

    func detail(_ id: String) async throws -> HubDetail {
        guard HubValidation.identifier(id) else { throw HubError.invalidIdentifier }
        let first = try await data(
            URL(string: "https://huggingface.co/api/models/\(id)?blobs=true")!, limit: 4 * 1024 * 1024)
        guard let root = try JSONSerialization.jsonObject(with: first) as? [String: Any],
            let model = Self.model(root), model.id == id,
            HubValidation.digest(model.revision, count: 40),
            let rows = root["siblings"] as? [[String: Any]], rows.count <= 10000
        else { throw HubError.malformedResponse }
        let files = rows.compactMap(Self.file)
        guard Set(files.map(\.path)).count == files.count else { throw HubError.malformedResponse }
        let revision = model.revision!
        var card = ""
        do {
            let bytes = try await data(
                URL(string: "https://huggingface.co/\(id)/raw/\(revision)/README.md")!, limit: 256 * 1024
            )
            card = String(data: bytes, encoding: .utf8) ?? ""
        } catch HubError.response(let status) where status == 404 || (model.gated && [401, 403].contains(status)) {
            // Publisher access can cover the optional card separately from public metadata.
        }
        return HubDetail(model: model, files: files, card: card)
    }

    private static func model(_ row: [String: Any]) -> HubModel? {
        guard let id = row["id"] as? String, HubValidation.identifier(id) else { return nil }
        let tags = (row["tags"] as? [String] ?? []).prefix(200).map { String($0.prefix(200)) }
        let gate = row["gated"] as? Bool ?? ((row["gated"] as? String).map { $0 != "false" } ?? false)
        return HubModel(
            id: id, downloads: max(0, (row["downloads"] as? Int) ?? 0),
            likes: max(0, (row["likes"] as? Int) ?? 0), tags: tags,
            gated: gate || row["private"] as? Bool == true,
            pipeline: (row["pipeline_tag"] as? String).map { String($0.prefix(100)) },
            revision: row["sha"] as? String)
    }
    private static func file(_ row: [String: Any]) -> HubFile? {
        guard let path = row["rfilename"] as? String, HubValidation.supportedPath(path) else {
            return nil
        }
        let lfs = row["lfs"] as? [String: Any]
        guard let number = (lfs?["size"] ?? row["size"]) as? NSNumber,
            number.int64Value > 0, number.int64Value <= HubValidation.maximumFileBytes
        else { return nil }
        let sha = (lfs?["sha256"] ?? lfs?["oid"]) as? String
        let blob = row["blobId"] as? String
        guard
            HubValidation.digest(sha, count: 64) || (lfs == nil && HubValidation.digest(blob, count: 40))
        else { return nil }
        return HubFile(
            path: path, bytes: number.int64Value, sha256: sha, gitBlobSHA1: lfs == nil ? blob : nil)
    }

    func request(_ url: URL) throws -> URLRequest {
        guard HubValidation.trustedURL(url, cdn: false) else { throw HubError.invalidIdentifier }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let token, !token.isEmpty {
            guard token.count <= 512,
                token.unicodeScalars.allSatisfy({ $0.value >= 33 && $0.value <= 126 })
            else {
                throw HubError.malformedResponse
            }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }
    private func data(_ url: URL, limit: Int) async throws -> Data {
        let session = sessionFactory(HubRedirects(cdn: false))
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request(url))
        guard let response = response as? HTTPURLResponse else { throw HubError.malformedResponse }
        guard response.statusCode == 200 else { throw HubError.response(response.statusCode) }
        return try await PrivateHTTP.read(
            bytes, response: response, limit: limit, overflow: HubError.oversized)
    }
}

enum HubNetworking {
    static func session(delegate: any URLSessionDelegate) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 24 * 60 * 60
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return URLSession(configuration: config, delegate: delegate, delegateQueue: queue)
    }
}

class HubRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let cdn: Bool
    private var redirects = 0  // Accessed only on the serial session delegate queue.
    init(cdn: Bool) { self.cdn = cdn }
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        redirects += 1
        guard redirects <= 6, let url = request.url, HubValidation.trustedURL(url, cdn: cdn) else {
            completionHandler(nil)
            return
        }
        var clean = request
        clean.setValue(nil, forHTTPHeaderField: "Authorization")
        clean.setValue(nil, forHTTPHeaderField: "Cookie")
        clean.setValue(nil, forHTTPHeaderField: "Referer")
        completionHandler(clean)
    }
}
