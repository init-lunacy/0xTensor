import Foundation
import SQLite3

/// SQLite access is serialized off the main actor. One transaction publishes both
/// the replay snapshot and its lookup rows. Interrupted runs supply no priors.
actor KnowledgeStore {
    let folder: URL
    init(folder: URL = StudioFiles.root) { self.folder = folder }

    private func database() throws -> Connection {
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
        let db = try database()
        let context = try run.plan.context()
        let id = run.id.uuidString
        let data = try JSONEncoder().encode(run)
        try db.exec("BEGIN IMMEDIATE")
        do {
            try db.query(
                "INSERT INTO runs VALUES(?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET finished=excluded.finished,body=excluded.body WHERE runs.finished=0",
                [
                    .text(id), .text(context), .number(run.date.timeIntervalSince1970),
                    .int(run.finished ? 1 : 0), .data(data),
                ])
            guard sqlite3_changes(db.handle) == 1 else {
                throw AppFailure("This run is already sealed.")
            }
            if run.finished && run.stableConditions && !run.resumed {
                for observation in run.measured {
                    try db.query(
                        "INSERT INTO pilots VALUES(?,?,?,?)",
                        [
                            .text(id), .text(context), .int(observation.index),
                            .data(try JSONEncoder().encode(observation)),
                        ])
                }
            }
            try db.exec("COMMIT")
        } catch {
            try? db.exec("ROLLBACK")
            throw error
        }
    }

    func history(_ plan: CampaignPlan) throws -> [PilotObservation] {
        guard plan.options.useHistory else { return [] }
        if plan.version == 3 {
            var candidates = [Campaign]()
            try database().query(
                """
                SELECT body FROM runs WHERE finished=1 AND json_extract(CAST(body AS TEXT),'$.plan.device.modelHash')=?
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

    func recent(context: String? = nil, limit: Int = 12) throws -> [Campaign] {
        var rows = [Campaign]()
        let filter = context == nil ? "" : " WHERE scope=? AND finished=1"
        var args: [Connection.Value] = context.map { [.text($0)] } ?? []
        args.append(.int(limit))
        try database().query("SELECT body FROM runs" + filter + " ORDER BY started DESC LIMIT ?", args) {
            rows.append(try JSONDecoder().decode(Campaign.self, from: $0))
        }
        return rows
    }
}

private final class Connection {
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
            PRAGMA foreign_keys=ON;
            CREATE TABLE IF NOT EXISTS runs(id TEXT PRIMARY KEY,scope TEXT NOT NULL,started REAL NOT NULL,finished INTEGER NOT NULL,body BLOB NOT NULL);
            CREATE TABLE IF NOT EXISTS pilots(run TEXT REFERENCES runs(id),scope TEXT,coordinate INTEGER,body BLOB NOT NULL,PRIMARY KEY(run,coordinate));
            CREATE INDEX IF NOT EXISTS by_model ON pilots(scope,coordinate);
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
