import Darwin
import Foundation

/// One launch's admission file. The router pins its inode and holds a shared
/// lock for each complete request. Keep this object alive until that router exits.
final class RouterAdmission {
    let path: String
    private let directory: String
    private let descriptor: Int32
    private let mutex = NSLock()

    init() throws {
        var template = Array(URL.temporaryDirectory.appending(path: "tensor-admission-XXXXXX").path.utf8CString)
        guard template.withUnsafeMutableBufferPointer({ mkdtemp($0.baseAddress!) }) != nil else {
            throw AppFailure("Cannot prepare private router admission.")
        }
        let folder = String(decoding: template.dropLast().map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let file = folder + "/gate"
        let fd = Darwin.open(file, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else {
            rmdir(folder)
            throw AppFailure("Cannot prepare private router admission.")
        }
        do {
            guard fchmod(fd, mode_t(0o600)) == 0 else {
                throw AppFailure("Cannot secure private router admission.")
            }
            try Self.write("closed\n", to: fd)
        } catch {
            Darwin.close(fd)
            unlink(file)
            rmdir(folder)
            throw error
        }
        directory = folder
        path = file
        descriptor = fd
    }

    /// Call only after the selection commit is durable and verification passed.
    func open() throws { try update("open\n") }

    /// Refuses an admitted turn without changing the marker or cancelling work.
    func close() throws { try update("closed\n") }

    private func update(_ marker: String) throws {
        // flock belongs to the open file description; serialize this object's
        // callers as well as excluding the router's independently opened readers.
        mutex.lock()
        defer { mutex.unlock() }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK {
                throw AppFailure("A conversation is still running. Wait for it to finish and retry.")
            }
            throw AppFailure("Cannot reserve router admission.")
        }
        defer { flock(descriptor, LOCK_UN) }
        var held = stat()
        var current = stat()
        guard fstat(descriptor, &held) == 0, lstat(path, &current) == 0,
            held.st_dev == current.st_dev, held.st_ino == current.st_ino
        else { throw AppFailure("Router admission changed. Restart the local engine.") }
        do {
            try Self.write(marker, to: descriptor)
        } catch {
            // An incomplete write must never intentionally publish admission.
            try? Self.write("closed\n", to: descriptor)
            throw error
        }
    }

    private static func write(_ marker: String, to fd: Int32) throws {
        guard ftruncate(fd, 0) == 0, lseek(fd, 0, SEEK_SET) == 0 else {
            throw AppFailure("Cannot update router admission.")
        }
        let bytes = Array(marker.utf8)
        var offset = 0
        try bytes.withUnsafeBytes { buffer in
            while offset < buffer.count {
                let count = Darwin.write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw AppFailure("Cannot update router admission.") }
                offset += count
            }
        }
        guard fsync(fd) == 0 else { throw AppFailure("Cannot sync router admission.") }
    }

    deinit {
        // Unlink before closing: a late request cannot reopen this launch's gate.
        unlink(path)
        Darwin.close(descriptor)
        rmdir(directory)
    }
}
