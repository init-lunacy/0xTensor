import CryptoKit
import Darwin
import Foundation

extension HubClient {
    /// A stable partial file is locked for the whole transfer. Cancellation keeps it for Range resume;
    /// only verified bytes are promoted to the destination name. No opaque token-bearing resume data.
    func download(
        _ file: HubFile, model: HubModel, folder: URL,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> URL {
        guard HubValidation.identifier(model.id) else { throw HubError.invalidIdentifier }
        guard let revision = model.revision, HubValidation.digest(revision, count: 40) else {
            throw HubError.unpinnedRevision
        }
        guard HubValidation.supportedPath(file.path), file.bytes > 0,
            file.bytes <= HubValidation.maximumFileBytes,
            HubValidation.digest(file.sha256, count: 64)
                || HubValidation.digest(file.gitBlobSHA1, count: 40)
        else { throw HubError.invalidFile }
        let manager = FileManager.default
        guard folder.isFileURL,
            folder.standardizedFileURL == folder.resolvingSymlinksInPath().standardizedFileURL,
            (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        else { throw HubError.unsafeDestination }
        let destination = folder.appendingPathComponent(file.path)
        if manager.fileExists(atPath: destination.path) {
            let existing = try HubDisk.open(destination, create: false)
            defer { try? existing.close() }
            try Task.checkCancellation()
            try HubDisk.verify(existing, file: file)
            progress(file.bytes)
            return destination
        }
        let partial = HubDisk.partialURL(file: file, model: model, folder: folder)
        let handle = try HubDisk.open(partial, create: true)
        defer { try? handle.close() }
        let start = try handle.seekToEnd()
        guard start <= UInt64(file.bytes) else { throw HubError.integrity }
        let free =
            (try manager.attributesOfFileSystem(forPath: folder.path)[.systemFreeSize] as? NSNumber)?
            .int64Value ?? 0
        if start < UInt64(file.bytes) {
            guard file.bytes - Int64(start) + 64 * 1024 * 1024 < free else {
                throw HubError.insufficientSpace
            }
            var request = try request(
                URL(string: "https://huggingface.co/\(model.id)/resolve/\(revision)/\(file.path)")!)
            if start > 0 { request.setValue("bytes=\(start)-", forHTTPHeaderField: "Range") }
            let transfer = HubTransfer(
                handle: handle, expected: file.bytes, start: Int64(start), progress: progress,
                sessionFactory: sessionFactory)
            try await transfer.run(request)
        }
        try Task.checkCancellation()
        do { try HubDisk.verify(handle, file: file) } catch {
            if !(error is CancellationError) { try? manager.removeItem(at: partial) }
            throw error
        }
        try Task.checkCancellation()
        guard !manager.fileExists(atPath: destination.path) else { throw HubError.unsafeDestination }
        try manager.moveItem(at: partial, to: destination)
        progress(file.bytes)
        return destination
    }
}

enum HubDisk {
    static func partialURL(file: HubFile, model: HubModel, folder: URL) -> URL {
        let identity =
            model.id + "\n" + (model.revision ?? "") + "\n" + file.path + "\n" + String(file.bytes)
            + "\n" + (file.sha256 ?? file.gitBlobSHA1 ?? "")
        let key = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(".maxplus-\(key).partial")
    }
    static func open(_ url: URL, create: Bool) throws -> FileHandle {
        let fd = Darwin.open(url.path, O_RDWR | O_NOFOLLOW | (create ? O_CREAT : 0), S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw HubError.unsafeDestination }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
            info.st_nlink == 1, info.st_uid == getuid()
        else {
            Darwin.close(fd)
            throw HubError.unsafeDestination
        }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            Darwin.close(fd)
            throw HubError.busy
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }
    static func verify(_ handle: FileHandle, file: HubFile) throws {
        guard try handle.seekToEnd() == UInt64(file.bytes) else { throw HubError.integrity }
        try handle.seek(toOffset: 0)
        var sha256 = SHA256()
        var sha1 = Insecure.SHA1()
        sha1.update(data: Data("blob \(file.bytes)\0".utf8))
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            sha256.update(data: chunk)
            sha1.update(data: chunk)
        }
        let actual256 = sha256.finalize().map { String(format: "%02x", $0) }.joined()
        let actual1 = sha1.finalize().map { String(format: "%02x", $0) }.joined()
        if let expected = file.sha256 {
            guard expected.lowercased() == actual256 else { throw HubError.integrity }
        } else if let expected = file.gitBlobSHA1 {
            guard expected.lowercased() == actual1 else { throw HubError.integrity }
        } else {
            throw HubError.integrity
        }
    }
}

/// The serial delegate queue owns the writer and counters. The lock only coordinates task
/// installation/cancellation with the calling task; URLSession calls completion exactly once.
private final class HubTransfer: HubRedirects, URLSessionDataDelegate, @unchecked Sendable {
    private let handle: FileHandle
    private let sessionFactory: @Sendable (any URLSessionDelegate) -> URLSession
    private let expected: Int64
    private var count: Int64
    private let progress: @Sendable (Int64) -> Void
    private var failure: (any Error)?
    private var lastReport: TimeInterval = 0
    private let lock = NSLock()
    private var task: URLSessionDataTask?
    private var cancelled = false
    private var continuation: CheckedContinuation<Void, any Error>?
    init(
        handle: FileHandle, expected: Int64, start: Int64, progress: @escaping @Sendable (Int64) -> Void,
        sessionFactory: @escaping @Sendable (any URLSessionDelegate) -> URLSession
    ) {
        self.handle = handle
        self.sessionFactory = sessionFactory
        self.expected = expected
        self.count = start
        self.progress = progress
        super.init(cdn: true)
    }
    func run(_ request: URLRequest) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Void, any Error>) in
                lock.lock()
                if cancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.continuation = continuation
                let session = sessionFactory(self)
                let task = session.dataTask(with: request)
                self.task = task
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            self.lock.lock()
            self.cancelled = true
            let task = self.task
            self.lock.unlock()
            task?.cancel()
        }
    }
    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        do {
            guard let http = response as? HTTPURLResponse else { throw HubError.malformedResponse }
            if http.statusCode == 206 {
                guard let value = http.value(forHTTPHeaderField: "Content-Range"),
                    value == "bytes \(count)-\(expected - 1)/\(expected)"
                else { throw HubError.malformedResponse }
            } else if http.statusCode == 200 {
                if count > 0 {
                    try handle.truncate(atOffset: 0)
                    try handle.seek(toOffset: 0)
                    count = 0
                }
            } else {
                throw HubError.response(http.statusCode)
            }
            guard
                response.expectedContentLength == -1
                    || response.expectedContentLength == expected - count,
                http.value(forHTTPHeaderField: "Content-Encoding").map({ $0 == "identity" }) ?? true
            else { throw HubError.integrity }
            progress(count)
            lastReport = ProcessInfo.processInfo.systemUptime
            completionHandler(.allow)
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        do {
            guard data.count <= expected - count else { throw HubError.oversized }
            try handle.write(contentsOf: data)
            count += Int64(data.count)
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastReport >= 0.1 || count == expected {
                progress(count)
                lastReport = now
            }
        } catch {
            failure = error
            dataTask.cancel()
        }
    }
    func urlSession(
        _ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?
    ) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        self.task = nil
        let wasCancelled = cancelled
        lock.unlock()
        session.finishTasksAndInvalidate()
        if wasCancelled {
            continuation?.resume(throwing: CancellationError())
        } else if let failure = failure ?? error {
            continuation?.resume(throwing: failure)
        } else if count != expected {
            continuation?.resume(throwing: HubError.integrity)
        } else {
            do {
                try handle.synchronize()
                continuation?.resume()
            } catch { continuation?.resume(throwing: error) }
        }
    }
}
