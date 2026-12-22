import Foundation

/// Manual comparisons and Auto Tune share one file per run. Autopilot campaigns
/// use KnowledgeStore instead, because they publish indexed observations atomically.
struct MeasurementArchive {
    let folder: URL
    init(folder: URL = StudioFiles.root.appending(path: "Runs")) { self.folder = folder }

    func prepare() throws {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    func newRun() throws -> URL {
        try prepare()
        return folder.appending(path: UUID().uuidString + ".json")
    }

    func load() -> (recent: [Measurement], interrupted: Measurement?) {
        guard
            let files = try? FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [
                    .contentModificationDateKey, .fileSizeKey, .isSymbolicLinkKey,
                ])
        else { return ([], nil) }
        let inputs = files.compactMap { file -> (URL, Date)? in
            guard file.pathExtension == "json",
                UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil,
                let info = try? file.resourceValues(forKeys: [
                    .contentModificationDateKey, .fileSizeKey, .isSymbolicLinkKey,
                ]),
                info.isSymbolicLink == false, (info.fileSize ?? Int.max) <= 4 << 20,
                let date = info.contentModificationDate
            else { return nil }
            return (file, date)
        }.sorted { $0.1 > $1.1 }
        var interrupted: Measurement?
        var available = [Measurement]()
        for (url, _) in inputs.prefix(12) {
            guard let data = try? StudioFiles.readDocument(url, limit: 4 << 20),
                let run = try? JSONDecoder().decode(Measurement.self, from: data)
            else { continue }
            if !run.finished, run.automatic?.options.adaptive == true,
                run.automatic?.options.recheck == true, run.automatic?.inventory != nil,
                run.automatic?.pilots.isEmpty == false,
                interrupted == nil, !available.contains(where: { $0.automatic != nil })
            {
                interrupted = run
            }
            if (try? run.validateReplay()) != nil { available.append(run) }
        }
        return (available, interrupted)
    }
}
