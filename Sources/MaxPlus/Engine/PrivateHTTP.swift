import Foundation

/// Services keep separate sessions and timeouts. Redirects must never move
/// a local prompt or a provider credential to another host.
enum PrivateHTTP {
    static func session(loopback: Bool, request: TimeInterval, resource: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        if loopback {
            config.connectionProxyDictionary = ["HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0]
        }
        config.timeoutIntervalForRequest = request
        config.timeoutIntervalForResource = resource
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }

    /// Enforce the cap even for chunked responses without a declared length.
    static func read(
        _ bytes: URLSession.AsyncBytes, response: URLResponse, limit: Int,
        overflow: any Error
    ) async throws -> Data {
        guard response.expectedContentLength <= limit else { throw overflow }
        var data = Data()
        for try await byte in bytes {
            if data.count % 4096 == 0 { try Task.checkCancellation() }
            guard data.count < limit else { throw overflow }
            data.append(byte)
        }
        try Task.checkCancellation()
        return data
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) { completionHandler(nil) }
}
