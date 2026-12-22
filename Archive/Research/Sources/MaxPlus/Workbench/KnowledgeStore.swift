import Foundation
import SQLite3

/// SQLite access is serialized off the main actor. One transaction publishes both
/// the replay snapshot and its lookup rows. Interrupted runs supply no priors.
actor KnowledgeStore {
    let folder: URL
    init(folder: URL = StudioFiles.root) { self.folder = folder }

    fileprivate func database() throws -> Connection {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = folder.appending(path: "Experiments.sqlite")
        guard url.resolvingSymlinksInPath().path == url.path else {
            throw AppFailure("Unsafe experiment storage.")
        }
        return try Connection(url)
    }

    func save(_ run: Campaign) throws {
        if run.finished { try run.validate() }
        try run.validateLedger()
        let db = try database()
        try db.exec("BEGIN IMMEDIATE")
        do {
            try write(run, to: db)
            try db.exec("COMMIT")
        } catch {
            try? db.exec("ROLLBACK")
            throw error
        }
    }

    fileprivate func write(_ run: Campaign, to db: Connection) throws {
        let context = try run.plan.context()
        let id = run.id.uuidString
        let data = try JSONEncoder().encode(run)
        try db.query(
            "INSERT INTO runs VALUES(?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET finished=excluded.finished,body=excluded.body WHERE runs.finished=0",
            [.text(id), .text(context), .number(run.date.timeIntervalSince1970),
             .int(run.finished ? 1 : 0), .data(data)])
        guard sqlite3_changes(db.handle) == 1 else { throw AppFailure("This run is already sealed.") }
        if run.plan.version == 5, let pending = run.ledger?.pending, pending.job.stage.full {
            // Exposure is recorded before execution, including aborted blocks. Its
            // identity ignores preferences and profile names across all campaigns.
            let family = try StudioFiles.fingerprint(run.plan.finalIDs.sorted())
            let lineage = run.ledger?.parent?.uuidString ?? id
            try db.query("INSERT OR IGNORE INTO exposures VALUES(?,?,?,?,?,?)",
                [.text(run.plan.suiteHash), .text(family), .text(run.plan.intent?.workload ?? run.plan.bankHash),
                 .text(id), .text(lineage), .number(pending.started.timeIntervalSince1970)])
        }
        if !run.plan.isComparison && run.finished && run.stableConditions && !run.resumed {
            for observation in run.measured {
                try db.query("INSERT INTO pilots VALUES(?,?,?,?)",
                    [.text(id), .text(context), .int(observation.index),
                     .data(try JSONEncoder().encode(observation))])
            }
        }
    }

    func history(_ plan: CampaignPlan) throws -> [PilotObservation] {
        guard plan.options.useHistory else { return [] }
        if plan.isComparison { return [] }
        if plan.version == 3 {
            var candidates = [Campaign]()
            try database().query(
                """
                SELECT body FROM runs WHERE finished=1 AND json_extract(CAST(body AS TEXT),'$.plan.version')=3 AND json_extract(CAST(body AS TEXT),'$.plan.device.modelHash')=?
                ORDER BY started DESC,id DESC LIMIT 64
                """, [.text(plan.device.modelHash)]
            ) { candidates.append(try JSONDecoder().decode(Campaign.self, from: $0)) }
            return try Experience.history(plan, from: candidates)
        }
        var result = [PilotObservation]()
        try database().query(
            """
            SELECT body FROM (SELECT p.coordinate,p.body,row_number() OVER
            (PARTITION BY p.coordinate ORDER BY p.rowid DESC) AS n FROM pilots p JOIN runs r ON p.run=r.id
            WHERE p.scope=? AND NOT EXISTS (
                SELECT 1 FROM json_each(CAST(r.body AS TEXT),'$.rows') AS sample
                WHERE json_extract(sample.value,'$.power') != json_extract(CAST(r.body AS TEXT),'$.plan.device.power')
                OR json_extract(sample.value,'$.lowPower') != json_extract(CAST(r.body AS TEXT),'$.plan.device.lowPower')
                OR json_extract(sample.value,'$.thermal') IN ('critical','serious')
            ))
            WHERE n=1 ORDER BY coordinate
            """, [.text(try plan.context())]
        ) {
            result.append(try JSONDecoder().decode(PilotObservation.self, from: $0))
        }
        return result
    }

    func finished(_ id: UUID) throws -> Campaign {
        var result: Campaign?
        try database().query("SELECT body FROM runs WHERE id=? AND finished=1", [.text(id.uuidString)]) {
            result = try JSONDecoder().decode(Campaign.self, from: $0)
        }
        guard let result, result.id == id, result.finished else {
            throw AppFailure("This completed experiment is unavailable.")
        }
        return result
    }

    func recent(context: String? = nil, limit: Int = 12) throws -> [Campaign] {
        var rows = [Campaign]()
        let filter = context == nil ? "" : " WHERE scope=? AND finished=1"
        var args: [Connection.Value] = context.map { [.text($0)] } ?? []
        args.append(.int(limit))
        try database().query("SELECT body FROM runs" + filter + " ORDER BY started DESC LIMIT ?", args) {
            // One incompatible record must not hide the entire history.
            if let run = try? JSONDecoder().decode(Campaign.self, from: $0),
               (2...5).contains(run.plan.version) { rows.append(run) }
        }
        return rows
    }
}

struct TuneProfileReference: Codable, Identifiable, Sendable {
    var id = UUID()
    let name: String
    let run: UUID
    let exactPlan: String
    let trial: Trial
    let scope: String
}

extension KnowledgeStore {
    /// Reopen local evidence; caller-supplied snapshots confer no ownership.
    func local(_ id: UUID) throws -> Campaign {
        var found: Campaign?
        try database().query("SELECT body FROM runs WHERE id=?", [.text(id.uuidString)]) {
            found = try JSONDecoder().decode(Campaign.self, from: $0)
        }
        guard let found, found.id == id else { throw AppFailure("Local tuning evidence is unavailable.") }
        try found.validate(allowPartial: true)
        return found
    }

    /// Compare-and-publish under the same SQLite writer lock. A second store
    /// connection cannot replace a pending job or continue a transferred parent.
    private func transition(_ source: Campaign, to run: Campaign) throws {
        try run.validateLedger()
        let expected = try StudioFiles.fingerprint(source)
        let db = try database()
        try db.exec("BEGIN IMMEDIATE")
        do {
            var matches = false
            try db.query("SELECT body FROM runs WHERE id=? AND finished=0", [.text(source.id.uuidString)]) {
                let stored = try JSONDecoder().decode(Campaign.self, from: $0)
                matches = try StudioFiles.fingerprint(stored) == expected
            }
            var transferred = false
            try db.query("SELECT CAST(child AS BLOB) FROM resumes WHERE parent=?", [.text(source.id.uuidString)]) { _ in transferred = true }
            guard matches, !transferred else {
                throw AppFailure("Tuning evidence changed or already has a continuation. Reopen the local run.")
            }
            try write(run, to: db)
            try db.exec("COMMIT")
        } catch {
            try? db.exec("ROLLBACK")
            throw error
        }
    }

    func begin(_ source: Campaign, job: JobSpec, reservedSeconds: Double) throws -> Campaign {
        guard source.plan.version == 5, !source.finished, source.ledger?.pending == nil,
            reservedSeconds.isFinite, reservedSeconds > 0, try source.next() == job else {
            throw AppFailure("This tuning block cannot be admitted.")
        }
        var run = source
        if run.ledger == nil { run.ledger = TuneLedger() }
        let exact = try StudioFiles.fingerprint(run.plan)
        run.ledger?.exactPlan = exact
        run.ledger?.pending = TuneLedger.Pending(job: job, reservedSeconds: reservedSeconds, started: Date())
        try transition(source, to: run)
        return run
    }

    func complete(_ source: Campaign, row: StudioRow, elapsed: Double) throws -> Campaign {
        guard let pending = source.ledger?.pending, pending.job == row.job,
            elapsed.isFinite, elapsed >= 0 else { throw AppFailure("Missing tuning block journal.") }
        var run = source
        run.rows.append(row)
        run.ledger?.pending = nil
        let extra = max(0, elapsed - row.setupSeconds - row.result.total)
        if extra > 0 {
            run.ledger?.charges.append(.init(afterRows: run.rows.count, seconds: extra, reason: "Block overhead"))
        }
        try run.validate(allowPartial: true)
        try transition(source, to: run)
        return run
    }

    func interrupt(_ source: Campaign, elapsed: Double, reason: String) throws -> Campaign {
        guard source.ledger?.pending != nil, elapsed.isFinite, elapsed >= 0 else {
            throw AppFailure("Missing interrupted block journal.")
        }
        var run = source
        run.ledger?.pending = nil
        run.ledger?.charges.append(.init(afterRows: run.rows.count, seconds: elapsed, reason: reason))
        try transition(source, to: run)
        return run
    }

    /// Exact compatibility and one child per source prevent budget resets. Repeat
    /// every block: neither a partial pilot nor a confirmation group is copied.
    func resume(_ id: UUID, plan: CampaignPlan) throws -> Campaign {
        var source = try local(id)
        let expectedSource = try StudioFiles.fingerprint(source)
        guard source.plan.version == 5, !source.finished,
            try StudioFiles.fingerprint(source.plan) == StudioFiles.fingerprint(plan) else {
            throw AppFailure("Model, device, policy or tuning plan changed. Start a fresh search.")
        }
        let db = try database()
        var used = false
        try db.query("SELECT CAST(child AS BLOB) FROM resumes WHERE parent=?", [.text(id.uuidString)]) { _ in used = true }
        guard !used else { throw AppFailure("This interrupted run already has a continuation.") }
        if let pending = source.ledger?.pending {
            source.ledger?.pending = nil
            source.ledger?.charges.append(.init(afterRows: source.rows.count,
                seconds: pending.reservedSeconds, reason: "Unknown crashed attempt; reserved bound charged"))
        }
        var run = Campaign(plan: plan, prior: [], resumed: true)
        run.ledger = TuneLedger(carriedSeconds: source.allInSeconds, parent: source.id,
            exactPlan: try StudioFiles.fingerprint(plan))
        try db.exec("BEGIN IMMEDIATE")
        do {
            var current = false
            try db.query("SELECT body FROM runs WHERE id=? AND finished=0", [.text(id.uuidString)]) {
                let stored = try JSONDecoder().decode(Campaign.self, from: $0)
                current = try StudioFiles.fingerprint(stored) == expectedSource
            }
            guard current else { throw AppFailure("Tuning evidence changed while resuming.") }
            try write(source, to: db)
            try write(run, to: db)
            try db.query("INSERT INTO resumes VALUES(?,?)", [.text(id.uuidString), .text(run.id.uuidString)])
            try db.exec("COMMIT")
        } catch {
            try? db.exec("ROLLBACK")
            throw error
        }
        return run
    }

    /// Publish the final verdict only after cleanup. Failed restores retain an
    /// interrupted record, so they cannot become application authority.
    func closeTune(_ snapshot: Campaign, restored: Bool, cleanup: Double) throws -> Campaign {
        var source = snapshot
        source.finished = false
        guard source.plan.intent != nil, source.ledger != nil, source.ledger?.pending == nil,
              source.ledger?.restored == nil else { throw AppFailure("Missing active tuning record.") }
        var run = snapshot
        run.ledger?.cleanupSeconds = cleanup
        run.ledger?.restored = restored
        if !restored { run.finished = false }
        try run.validate(allowPartial: true)
        try transition(source, to: run)
        return run
    }

    /// Two consecutive local sessions must select the same profile on the
    /// identical device and workload. A replay file alone has no such history.
    func reproduced(_ id: UUID, trial: Trial) throws -> Bool {
        let current = try finished(id)
        guard let intent = current.plan.intent, intent.diagnosticOnly != true,
              TuneCalibration.supports(intent.preferences, calibration: intent.calibration),
              intent.preferences.alternateRoute == nil, intent.research == nil else { return false }
        let exact = try StudioFiles.fingerprint(current.plan)
        let history = try recent(context: current.plan.context(), limit: 2)
        guard history.count == 2, history.first?.id == id else { return false }
        for run in history {
            if intent.isSplash,
               run.at(.final).first?.provider?.splash?.sameModel(as: current.at(.final).first?.provider?.splash) != true {
                return false
            }
            guard run.ledger?.restored == true, run.ledger?.exactPlan == exact,
                  try StudioFiles.fingerprint(run.plan) == exact,
                  try run.report().winner == trial else { return false }
        }
        return true
    }

    func exposureCount(_ plan: CampaignPlan) throws -> Int {
        var count = 0
        try database().query("SELECT CAST(count(*) AS BLOB) FROM exposures WHERE suite=? AND family=? AND grader=?",
            [.text(plan.suiteHash), .text(try StudioFiles.fingerprint(plan.finalIDs.sorted())), .text(plan.intent?.workload ?? plan.bankHash)]) {
                count = Int(String(decoding: $0, as: UTF8.self)) ?? 0
            }
        return count
    }

    /// Compatible screening is exploratory only; this API never inserts it into
    /// a decision prefix or substitutes it for fresh controls and confirmation.
    func discovery(_ plan: CampaignPlan, excluding id: UUID? = nil) throws -> [StudioRow] {
        guard plan.version == 5 else { return [] }
        let scope = try measurementScope(plan)
        return try recent(limit: 64).filter {
            $0.id != id && $0.finished && $0.plan.version == 5 && $0.stableConditions
                && (try? measurementScope($0.plan)) == scope && (try? $0.validate()) != nil
        }.flatMap { $0.rows.filter { $0.job.stage == .pilot } }
    }

    private func measurementScope(_ plan: CampaignPlan) throws -> String {
        struct Scope: Encodable {
            let version: Int
            let device: DeviceStamp
            let bankHash, suiteHash, workload, calibration: String
            let finalIDs: [String]
            let toolIDs: [String]?
            let trials: [Trial]
        }
        guard let intent = plan.intent, plan.version == 5 else {
            throw AppFailure("This record has no tuning measurement scope.")
        }
        return try StudioFiles.fingerprint(Scope(version: plan.version, device: plan.device,
            bankHash: plan.bankHash, suiteHash: plan.suiteHash, workload: intent.workload,
            calibration: intent.calibration, finalIDs: plan.finalIDs, toolIDs: plan.toolIDs,
            trials: intent.trials))
    }

    func saveProfile(name: String, run id: UUID, trial: Trial) throws -> TuneProfileReference {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let run = try finished(id)
        try run.validate()
        guard run.plan.version == 5, !name.isEmpty, name.count <= 120,
            try run.report().winner == trial else { throw AppFailure("Only a locally verified result can be saved as a profile.") }
        let reference = TuneProfileReference(name: name, run: id,
            exactPlan: try StudioFiles.fingerprint(run.plan), trial: trial, scope: try run.plan.context())
        try database().query("INSERT INTO tune_profiles VALUES(?,?,?,?)",
            [.text(reference.id.uuidString), .text(name), .text(id.uuidString), .data(try JSONEncoder().encode(reference))])
        return reference
    }

    func profiles() throws -> [TuneProfileReference] {
        var result: [TuneProfileReference] = []
        try database().query("SELECT body FROM tune_profiles ORDER BY name,id", []) {
            result.append(try JSONDecoder().decode(TuneProfileReference.self, from: $0))
        }
        return result
    }

    func resolveProfile(_ id: UUID, plan: CampaignPlan) throws -> TuneProfileReference {
        guard let reference = try profiles().first(where: { $0.id == id }),
            reference.exactPlan == (try StudioFiles.fingerprint(plan)) else {
            throw AppFailure("This saved profile is stale for the current model, device or policy.")
        }
        let run = try finished(reference.run)
        try run.validate()
        guard try StudioFiles.fingerprint(run.plan) == reference.exactPlan,
            try run.report().winner == reference.trial else { throw AppFailure("Saved profile evidence changed.") }
        return reference
    }
}

fileprivate final class Connection {
    enum Value {
        case int(Int)
        case number(Double)
        case text(String)
        case data(Data)
    }
    let handle: OpaquePointer
    init(_ file: URL) throws {
        var value: OpaquePointer?
        guard
            sqlite3_open_v2(
                file.path, &value,
                SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
                    | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK, let value
        else {
            sqlite3_close(value)
            throw AppFailure("Unable to open the experiment database.")
        }
        handle = value
        sqlite3_busy_timeout(handle, 3000)
        try exec(
            """
            PRAGMA trusted_schema=OFF;
            PRAGMA journal_mode=WAL;
            PRAGMA synchronous=FULL;
            PRAGMA foreign_keys=ON;
            CREATE TABLE IF NOT EXISTS runs(id TEXT PRIMARY KEY,scope TEXT NOT NULL,started REAL NOT NULL,finished INTEGER NOT NULL,body BLOB NOT NULL);
            CREATE TABLE IF NOT EXISTS pilots(run TEXT REFERENCES runs(id),scope TEXT,coordinate INTEGER,body BLOB NOT NULL,PRIMARY KEY(run,coordinate));
            CREATE INDEX IF NOT EXISTS by_model ON pilots(scope,coordinate);
            CREATE TABLE IF NOT EXISTS exposures(suite TEXT NOT NULL,family TEXT NOT NULL,grader TEXT NOT NULL,run TEXT NOT NULL REFERENCES runs(id),lineage TEXT NOT NULL,first_use REAL NOT NULL,PRIMARY KEY(suite,family,grader,run));
            CREATE TABLE IF NOT EXISTS resumes(parent TEXT PRIMARY KEY REFERENCES runs(id),child TEXT UNIQUE NOT NULL REFERENCES runs(id));
            CREATE TABLE IF NOT EXISTS tune_profiles(id TEXT PRIMARY KEY,name TEXT NOT NULL,run TEXT NOT NULL REFERENCES runs(id),body BLOB NOT NULL);

            """)
    }
    deinit { sqlite3_close(handle) }
    var failure: AppFailure {
        AppFailure("Experiment database · " + String(cString: sqlite3_errmsg(handle)))
    }
    func exec(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw failure }
    }
    func query(_ sql: String, _ bindings: [Value], row: (Data) throws -> Void = { _ in }) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else { throw failure }
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (offset, value) in bindings.enumerated() {
            let i = Int32(offset + 1)
            let code: Int32
            switch value {
            case .int(let v): code = sqlite3_bind_int64(stmt, i, Int64(v))
            case .number(let v): code = sqlite3_bind_double(stmt, i, v)
            case .text(let v): code = sqlite3_bind_text(stmt, i, v, -1, transient)
            case .data(let v):
                code = v.withUnsafeBytes {
                    sqlite3_bind_blob(stmt, i, $0.baseAddress, Int32($0.count), transient)
                }
            }
            guard code == SQLITE_OK else { throw failure }
        }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_DONE: return
            case SQLITE_ROW:
                guard let bytes = sqlite3_column_blob(stmt, 0) else { throw failure }
                try row(Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 0))))
            default: throw failure
            }
        }
    }
}
