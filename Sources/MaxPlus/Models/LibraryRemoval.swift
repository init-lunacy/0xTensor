import Darwin
import Foundation

/// One exact, separately published GGUF copy. Never infer ownership from size or a display name.
struct LibraryRemoval: Equatable, Sendable {
    let asset: ModelAsset
    let package: ModelPackage
    private let directoryID: UInt64

    init?(_ asset: ModelAsset, receipts: [ModelReceipt]) {
        let matches = receipts.filter { $0.id == asset.id }
        guard asset.valid, asset.gguf, !asset.splash, matches.count == 1,
              let receipt = matches.first, let created = receipt.createdDirectory,
              receipt.package.valid, receipt.package.format == .gguf else { return nil }
        self.asset = asset
        package = receipt.package
        directoryID = created
    }

    func allowed(in record: SelectionRecord) -> Bool {
        guard record.version == 1, record.pending == nil else { return false }
        return record.current.profile.deployment?.source.id != asset.id &&
            record.previous?.profile.deployment?.source.id != asset.id
    }

    func checkSelection(_ selections: SelectionStore) throws {
        guard allowed(in: try selections.load()) else {
            throw AppFailure("This copy is selected or needed to undo a model switch.")
        }
        let folder = selections.url.deletingLastPathComponent()
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path)
            where name.hasPrefix("Selection-") && name.hasSuffix(".backup") {
            let file = folder.appending(path: name)
            guard file.path == file.resolvingSymlinksInPath().path,
                  let data = try? StudioFiles.readDocument(file, limit: 1 << 20),
                  let backup = try? JSONDecoder().decode(SelectionRecord.self, from: data),
                  allowed(in: backup) else {
                throw AppFailure("A recovery backup may need this model. Its files were kept.")
            }
        }
    }

    /// Hash off the main actor. Recheck identities after hashing and under the selection lock.
    func verify(in shelf: URL) throws -> Verified {
        let folder = shelf.appending(path: asset.id)
        let result = try Verified(folder: folder, directoryID: directoryID)
        guard try ModelAsset.load(folder, expectedGGUF: package.files[0]) == asset else { throw HubError.integrity }
        let file = try HubDisk.open(folder.appending(path: "model.gguf"), create: false)
        defer { file.releaseLock() }
        try HubDisk.verify(file, file: package.files[0])
        return result
    }

    struct Verified: Sendable {
        let folder: URL
        private let directoryID: UInt64
        private let stamps: [Stamp]

        fileprivate init(folder: URL, directoryID: UInt64) throws {
            self.folder = folder
            self.directoryID = directoryID
            stamps = try Self.inspect(folder, directoryID)
        }

        func checkUnchanged() throws {
            guard try Self.inspect(folder, directoryID) == stamps else { throw HubError.unsafeDestination }
        }

        private struct Stamp: Equatable {
            let inode: UInt64
            let seconds, nanoseconds: Int
        }

        private static func inspect(_ folder: URL, _ directoryID: UInt64) throws -> [Stamp] {
            let names = ["asset.json", "model.gguf"]
            var directory = stat(), home = stat()
            guard folder.path == folder.resolvingSymlinksInPath().path,
                  lstat(folder.path, &directory) == 0, directory.st_ino == directoryID,
                  directory.st_mode & S_IFMT == S_IFDIR, directory.st_uid == getuid(),
                  stat(NSHomeDirectory(), &home) == 0, home.st_dev == directory.st_dev,
                  try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == names
            else { throw HubError.unsafeDestination }
            return try names.map { name in
                let path = folder.appending(path: name).path
                var entry = stat(), reader: pid_t = 0
                guard lstat(path, &entry) == 0, entry.st_uid == getuid(), entry.st_nlink == 1,
                      entry.st_mode & S_IFMT == S_IFREG, entry.st_dev == directory.st_dev
                else { throw HubError.unsafeDestination }
                guard proc_listpidspath(UInt32(PROC_ALL_PIDS), 0, path, 0, &reader, Int32(MemoryLayout<pid_t>.size)) == 0
                else { throw AppFailure("A model file may still be open. Close it and try again.") }
                return Stamp(inode: entry.st_ino, seconds: entry.st_ctimespec.tv_sec,
                             nanoseconds: entry.st_ctimespec.tv_nsec)
            }
        }
    }
}
