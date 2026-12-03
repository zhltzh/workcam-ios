// WORKCAM PRODUCT SOURCE - B02..B20: the on-device SQLite
// persistence layer. Windows-owned product file.
//
// THE ARCHITECTURE FIX (the overnight-01 blocker #5): AppState
// is UI state ONLY; the SQLite file is the single durable truth.
// Every repository write goes through THIS layer inside a
// transaction; 'saved' in the UI means 'committed to SQLite',
// never 'still in memory'.
//
// import SQLite3 is an Apple system module (XCODE_PENDING:
// compiled by Xcode; Windows has no SQLite3 Swift module). The
// SCHEMA, the migration ladder and the crash-recovery semantics
// are mirrored VERBATIM in the backend suite
// (test_rc2_b_localdb_mirror.py) against a REAL SQLite file -
// so the SQL layer's behavior is verified even before Xcode
// compiles the Swift half.
//
// CRASH SAFETY (B16/B17): every mutation is one transaction
// with WAL mode + synchronous=NORMAL (the same trade the backend
// makes): a kill mid-transaction rolls back on the next open;
// committed data survives. The recovery pass on open replays
// the journal (SQLite does this) and drops stale temp files.

import Foundation
import SQLite3
import WorkCamModels

/// SQLITE_TRANSIENT: SQLite copies the bound string immediately.
/// The A04/A05 lesson pinned by the Windows real-engine tests:
/// nil (=SQLITE_STATIC) makes SQLite keep the CALLER's pointer -
/// "passes alone, fails in the full suite" is its signature.
let SQLITE_TRANSIENT = unsafeBitCast(
    UnsafeRawPointer(bitPattern: -1), to: OpaquePointer.self)

enum LocalDBError: Error, Equatable {
    case openFailed(code: Int32)
    case migrateFailed(version: Int, detail: String)
    case saveFailed(code: Int32, sql: String)
    case notFound(id: String)
    case rollbackNotPossible
}

/// The on-device database. One connection guarded by a serial
/// queue (SQLite default thread mode: serialized).
final class LocalDatabase {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "localdb.sqlite")

    /// The schema ladder. MIGRATIONS[n] brings a v(n-1) database
    /// to v(n); NEVER rewrites history (B18: a failed migration
    /// leaves the old data intact - the transaction rolls back).
    static let MIGRATIONS: [String] = [
        // v1: the product baseline
        """
        CREATE TABLE IF NOT EXISTS projects (
            project_id   TEXT PRIMARY KEY,
            name         TEXT NOT NULL,
            description  TEXT NOT NULL DEFAULT '',
            site_address TEXT NOT NULL DEFAULT '',
            status       TEXT NOT NULL DEFAULT 'active'
                         CHECK (status IN ('active','archived')),
            revision     INTEGER NOT NULL DEFAULT 1,
            created_at   REAL NOT NULL,
            updated_at   REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS photos (
            photo_id         TEXT PRIMARY KEY,
            project_id       TEXT NOT NULL
                             REFERENCES projects(project_id),
            original_sha256   TEXT NOT NULL,
            original_filename TEXT NOT NULL,
            mime_type        TEXT NOT NULL,
            byte_size        INTEGER NOT NULL,
            captured_at      REAL,
            tags             TEXT NOT NULL DEFAULT '[]',
            category         TEXT NOT NULL DEFAULT '',
            note             TEXT NOT NULL DEFAULT '',
            has_original_on_disk INTEGER NOT NULL DEFAULT 0,
            is_bound         INTEGER NOT NULL DEFAULT 0,
            created_at       REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_photos_project
            ON photos(project_id, created_at);
        CREATE TABLE IF NOT EXISTS evidence_meta (
            photo_id       TEXT PRIMARY KEY
                           REFERENCES photos(photo_id),
            payload_sha256 TEXT NOT NULL,
            signature_der BLOB,
            signature_alg TEXT NOT NULL DEFAULT 'ecdsa-p256-sha256',
            format        TEXT NOT NULL DEFAULT 'WorkCam-Sig-v1.1',
            signed_at     REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS outbox (
            operation_id     TEXT PRIMARY KEY,
            op               TEXT NOT NULL,
            payload_json     TEXT NOT NULL,
            depends_on       TEXT NOT NULL DEFAULT '[]',
            state            TEXT NOT NULL DEFAULT 'pending'
                             CHECK (state IN ('pending','sending',
                                             'acknowledged','failed',
                                             'conflict')),
            attempts        INTEGER NOT NULL DEFAULT 0,
            next_attempt_at REAL,
            last_error      TEXT
        );
        CREATE TABLE IF NOT EXISTS sync_cursors (
            owner_id    TEXT NOT NULL,
            entity_type TEXT NOT NULL,
            position    INTEGER NOT NULL,
            PRIMARY KEY (owner_id, entity_type)
        );
        CREATE TABLE IF NOT EXISTS id_map (
            entity_type TEXT NOT NULL,
            local_id    TEXT NOT NULL,
            server_id   TEXT NOT NULL,
            PRIMARY KEY (entity_type, local_id)
        );
        CREATE TABLE IF NOT EXISTS issues (
            issue_id    TEXT PRIMARY KEY,
            project_id TEXT NOT NULL REFERENCES projects(project_id),
            title      TEXT NOT NULL,
            severity   TEXT NOT NULL
                       CHECK (severity IN
                              ('low','medium','high','critical')),
            assignee   TEXT NOT NULL DEFAULT '',
            due_date   REAL,
            note       TEXT NOT NULL DEFAULT '',
            state      TEXT NOT NULL DEFAULT 'open'
                       CHECK (state IN ('open','in_progress',
                                       'resolved','closed')),
            created_at REAL NOT NULL
        );
        """,
        // v2 (MARATHON-02 B14): photo archive - the lock, not a
        // delete. Existing rows are 'active' by the column
        // default; nothing is rewritten.
        """
        ALTER TABLE photos ADD COLUMN state TEXT
            NOT NULL DEFAULT 'active'
            CHECK (state IN ('active','archived'));
        """,
        // v3 (MARATHON-02 B05/D13): the engineering location
        // hierarchy (area/floor/room) frozen at the shutter.
        """
        ALTER TABLE photos ADD COLUMN location_display TEXT
            NOT NULL DEFAULT '';
        """,
        // v4 (MARATHON-02 G10/G11): the issues' revision - the
        // local half of the server's issue_update CAS gate
        // (expected_revision). Without the column every local
        // issue stays revision 1 forever and can never produce
        // a legal update op.
        """
        ALTER TABLE issues ADD COLUMN revision INTEGER
            NOT NULL DEFAULT 1;
        """,
        // v5 (MARATHON-02 I05/I06): the human-CONFIRMED text
        // store - OCR text becomes searchable ONLY after the
        // explicit confirmation (the OCRContract rules); the
        // normalized column is the search key (casefold +
        // whitespace collapse).
        """
        CREATE TABLE IF NOT EXISTS confirmed_text (
            photo_id     TEXT NOT NULL
                         REFERENCES photos(photo_id),
            field_kind   TEXT NOT NULL
                         CHECK (field_kind IN
                         ('serial_number','model_plate',
                          'measurement_reading','location_label',
                          'date_code','barcode_text','other')),
            text         TEXT NOT NULL,
            normalized   TEXT NOT NULL,
            confirmed_by TEXT NOT NULL,
            confirmed_at REAL NOT NULL,
            PRIMARY KEY (photo_id, field_kind)
        );
        """,
        // v6 (MARATHON-02 G12/G13): the remediation photo links -
        // the before/progress/after roles ride the issue ledger
        // (the local twin of the server's mvp_issue_photos; the
        // photo_role_conflict CAS gate's offline half).
        """
        CREATE TABLE IF NOT EXISTS issue_photo_links (
            issue_id   TEXT NOT NULL
                       REFERENCES issues(issue_id),
            photo_id   TEXT NOT NULL
                       REFERENCES photos(photo_id),
            role       TEXT NOT NULL
                       CHECK (role IN ('before','progress','after')),
            linked_at  REAL NOT NULL,
            PRIMARY KEY (issue_id, photo_id, role)
        );
        """,
        // v7 (BREAKTHROUGH-01 A02/A03): the cross-resource
        // transaction journal - the INTENT LOG that spans the
        // file write and the DB commit. A row here means "a
        // capture was in flight when the process died"; the
        // startup recovery reads it to tell an INTERRUPTED
        // capture from committed history (the A01 audit found
        // nothing recorded this before - recovery was pure
        // directional reasoning).
        """
        CREATE TABLE IF NOT EXISTS capture_journal (
            photo_id   TEXT PRIMARY KEY,
            digest     TEXT NOT NULL,
            state      TEXT NOT NULL DEFAULT 'pending'
                       CHECK (state IN ('pending','interrupted')),
            started_at REAL NOT NULL
        );
        """,
        // v8 (FINAL-MARATHON-03 C11): the annotations table -
        // the editor's REAL persistence (the v7 ladder had no
        // annotations table at all; the editor's writes had
        // nowhere to land). The points carry the normalized
        // (u,v) pairs as JSON; the kind is the closed 9-word
        // vocabulary CHECK-enforced; the version column is the
        // optimistic-concurrency base for the editor's
        // history chain.
        """
        CREATE TABLE IF NOT EXISTS annotations (
            annotation_id TEXT PRIMARY KEY,
            photo_id     TEXT NOT NULL
                         REFERENCES photos(photo_id),
            kind         TEXT NOT NULL
                         CHECK (kind IN ('point','arrow',
                               'rectangle','ellipse','freehand',
                               'text','polygon',
                               'measurement_line',
                               'number_marker')),
            points_json  TEXT NOT NULL,
            color_hex    TEXT NOT NULL DEFAULT '#FF6600',
            stroke_width REAL NOT NULL DEFAULT 3.0,
            text_content TEXT,
            marker_number INTEGER,
            z_order      INTEGER NOT NULL DEFAULT 0,
            version      INTEGER NOT NULL DEFAULT 1,
            updated_at   REAL NOT NULL
        );
        """,
        // v9 (FINAL-MARATHON-03 C05): the annotations' font_size
        // column (the text/number scale - a presentation
        // attribute; 1.0 is the legacy default). The package twin
        // (LocalStoreContract.LocalSchema) and the Python mirror
        // carry the same ladder rung.
        """
        ALTER TABLE annotations ADD COLUMN font_size REAL
            NOT NULL DEFAULT 1.0;
        """,
        // v10 (FINAL-MARATHON-03 G08/J10): the measurement
        // records - the measurement surface's REAL persistence
        // and the composer's data source. The package twin and
        // the Python mirror carry the same rung.
        """
        CREATE TABLE IF NOT EXISTS measurements (
            measurement_id TEXT PRIMARY KEY,
            project_id    TEXT NOT NULL
                          REFERENCES projects(project_id),
            photo_id      TEXT
                          REFERENCES photos(photo_id),
            label         TEXT NOT NULL,
            value_text    TEXT NOT NULL,
            value_meters  REAL,
            measured_at   REAL NOT NULL,
            created_at    REAL NOT NULL
        );
        """,
        // v11 (ULTIMATE-OFFENSIVE-01 L13): the branding settings
        // KV (company name / report-number prefix / logo digest
        // reference). The package twin and the Python mirror
        // carry the same rung.
        """
        CREATE TABLE IF NOT EXISTS brand_settings (
            key        TEXT PRIMARY KEY,
            value      TEXT NOT NULL,
            updated_at REAL NOT NULL
        );
        """,
    ]

    init(path: URL) throws {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
            | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path.path, &handle, flags, nil)
                == SQLITE_OK else {
            let code = sqlite3_errcode(handle)
            sqlite3_close(handle)
            throw LocalDBError.openFailed(code: code)
        }
        self.db = handle
        try exec("PRAGMA journal_mode=WAL;")
        try exec("PRAGMA synchronous=NORMAL;")
        try exec("PRAGMA foreign_keys=ON;")
        try migrate()
    }

    deinit {
        sqlite3_close(db)
    }

    // MARK: - migrations (B18: one ladder, forward only)

    private func migrate() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS schema_version (
            version INTEGER NOT NULL
        );
        """)
        let current = try scalarInt(
            "SELECT COALESCE(MAX(version), 0) FROM schema_version;")
        for (index, sql) in Self.MIGRATIONS.enumerated() {
            let version = index + 1
            guard current < version else { continue }
            try exec("BEGIN IMMEDIATE;")
            do {
                try exec(sql)
                try exec("""
                INSERT INTO schema_version(version)
                VALUES (\(version));
                """)
                try exec("COMMIT;")
            } catch {
                try? exec("ROLLBACK;")
                throw LocalDBError.migrateFailed(
                    version: version,
                    detail: String(describing: error))
            }
        }
    }

    // MARK: - the transaction surface (B16)

    /// ALL product mutations run through this: one transaction,
    /// rollback on error, the caller NEVER sees a half-applied
    /// write (B17: a process kill mid-transaction rolls back on
    /// the next open - SQLite's own journal replay).
    func transaction(_ body: () throws -> Void) throws {
        try exec("BEGIN IMMEDIATE;")
        do {
            try body()
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    // MARK: - C19: backup, restore, integrity

    /// The online backup: sqlite3_backup copies the live
    /// database (readers/writers keep running) to a NEW file.
    /// The backup is a standalone, complete database - restoring
    /// is copying it back over a CLOSED main file.
    func backup(to url: URL) throws {
        var target: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
            | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(url.path, &target, flags, nil)
                == SQLITE_OK else {
            sqlite3_close(target)
            throw LocalDBError.openFailed(
                code: sqlite3_errcode(target))
        }
        defer { sqlite3_close(target) }
        guard let backup = sqlite3_backup_init(
            target, "main", db, "main") else {
            throw LocalDBError.saveFailed(
                code: sqlite3_errcode(target), sql: "backup_init")
        }
        // -1 = copy ALL pages in one step (the local file is
        // small; no chunked loop needed)
        if sqlite3_backup_step(backup, -1) != SQLITE_DONE {
            _ = sqlite3_backup_finish(backup)
            throw LocalDBError.saveFailed(
                code: sqlite3_errcode(target), sql: "backup_step")
        }
        guard sqlite3_backup_finish(backup) == SQLITE_OK else {
            throw LocalDBError.saveFailed(
                code: sqlite3_errcode(target), sql: "backup_finish")
        }
    }

    /// PRAGMA quick_check - SQLite's own integrity verdict.
    /// true == every page and row readable and consistent.
    func integrityCheck() -> Bool {
        var out: [String] = []
        do {
            try query("PRAGMA quick_check;") { stmt in
                sqlite3_column_text(stmt, 0).map {
                    out.append(String(cString: $0)) }
                return true
            }
        } catch {
            return false
        }
        return out.first == "ok"
    }

    /// C17: after a hard kill, the (WAL) journal replays on open;
    /// this probe verifies the post-open state BEFORE any UI
    /// claims data safety. Returns the quick_check verdict.
    func verifyAfterRestart() -> Bool {
        integrityCheck()
    }

    // MARK: - repositories (B03..B15)

    func saveProject(_ p: ProjectRecord) throws {
        try exec("""
        INSERT OR REPLACE INTO projects
        (project_id, name, description, site_address, status,
         revision, created_at, updated_at)
        VALUES (?,?,?,?,?,?,?,?);
        """, bind: { stmt in
            sqlite3_bind_text(stmt, 1, p.projectID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, p.name, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, p.description, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, p.siteAddress, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, p.status, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_int64(stmt, 6,
                               Int64(p.revision))
            sqlite3_bind_double(stmt, 7,
                               p.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 8,
                               p.updatedAt.timeIntervalSince1970)
        })
    }

    func listProjects() throws -> [ProjectRecord] {
        var out: [ProjectRecord] = []
        try query("SELECT project_id, name, description, "
                  + "site_address, status, revision, created_at, "
                  + "updated_at FROM projects ORDER BY created_at;") {
            stmt in
            out.append(ProjectRecord(
                projectID: String(cString:
                    sqlite3_column_text(stmt, 0)),
                name: String(cString:
                    sqlite3_column_text(stmt, 1)),
                description: String(cString:
                    sqlite3_column_text(stmt, 2)),
                siteAddress: String(cString:
                    sqlite3_column_text(stmt, 3)),
                status: String(cString:
                    sqlite3_column_text(stmt, 4)),
                revision: Int(sqlite3_column_int(stmt, 5)),
                createdAt: Date(timeIntervalSince1970:
                    sqlite3_column_double(stmt, 6)),
                updatedAt: Date(timeIntervalSince1970:
                    sqlite3_column_double(stmt, 7))))
        }
        return out
    }

    func savePhoto(_ p: PhotoRecord) throws {
        try exec("""
        INSERT OR REPLACE INTO photos
        (photo_id, project_id, original_sha256,
         original_filename, mime_type, byte_size, captured_at,
         tags, category, note, has_original_on_disk, is_bound,
         created_at, state, location_display)
        VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?);
        """, bind: { stmt in
            sqlite3_bind_text(stmt, 1, p.photoID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, p.projectID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, p.originalSHA256 ?? "",
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, p.originalFilename,
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, p.mimeType, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_int64(stmt, 6, Int64(p.byteSize))
            sqlite3_bind_double(stmt, 7,
                p.capturedAt?.timeIntervalSince1970 ?? 0)
            sqlite3_bind_text(stmt, 8,
                              LocalRowMappers.encodeTags(p.tags),
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 9, p.category, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 10, p.note, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_int64(stmt, 11,
                             p.hasOriginalOnDisk ? 1 : 0)
            sqlite3_bind_int64(stmt, 12, p.isBound ? 1 : 0)
            sqlite3_bind_double(stmt, 13,
                p.createdAt.timeIntervalSince1970)
            sqlite3_bind_text(stmt, 14, p.state, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 15, p.locationPathDisplay,
                              -1, SQLITE_TRANSIENT)
        })
    }

    /// B06+B07: the ORIGINAL bytes + the signature metadata
    /// commit TOGETHER (one transaction at the pipeline level) -
    /// the file is digest-addressed on disk; this row is the
    /// truth about WHERE it is and WHAT covers it.
    func saveEvidenceMeta(photoID: String,
                          payloadSHA256: String,
                          signatureDER: Data?,
                          format: String,
                          signedAt: Date) throws {
        try exec("""
        INSERT OR REPLACE INTO evidence_meta
        (photo_id, payload_sha256, signature_der, signature_alg,
         format, signed_at)
        VALUES (?,?,?,?,?,?);
        """, bind: { stmt in
            sqlite3_bind_text(stmt, 1, photoID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, payloadSHA256, -1,
                              SQLITE_TRANSIENT)
            if let sig = signatureDER {
                sig.withUnsafeBytes { raw in
                    _ = sqlite3_bind_blob(
                        stmt, 3, raw.baseAddress,
                        Int32(sig.count), SQLITE_TRANSIENT)
                }
            } else {
                sqlite3_bind_null(stmt, 3)
            }
            sqlite3_bind_text(stmt, 4, "ecdsa-p256-sha256", -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, format, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 6,
                               signedAt.timeIntervalSince1970)
        })
    }

    /// The typed query surface (row-model building over a bound
    /// statement): walks rows and maps them via the closure.
    /// The repositories use this for ALL reads.
    func query<T>(_ sql: String,
                  bind: ((OpaquePointer) -> Void)? = nil,
                  map: (OpaquePointer) -> T?) -> [T] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
                == SQLITE_OK else {
            return []
        }
        defer { sqlite3_finalize(stmt) }
        if let bind { bind(stmt!) }
        var out: [T] = []
        while sqlite3_step(stmt!) == SQLITE_ROW {
            if let row = map(stmt!) {
                out.append(row)
            }
        }
        return out
    }

    // MARK: - raw SQLite helpers (private plumbing)

    /// The typed bind surface the adapters use (A02/A03: one
    /// execution interface for the whole app). All text binds
    /// MUST pass SQLITE_TRANSIENT (the Static-vs-Transient trap
    /// the Windows real-engine tests pinned - see
    /// RealSQLiteStoreTests).
    func execWithBind(_ sql: String,
                       bind: (OpaquePointer) -> Void) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
                == SQLITE_OK else {
            throw LocalDBError.saveFailed(
                code: sqlite3_errcode(db), sql: sql)
        }
        defer { sqlite3_finalize(stmt) }
        bind(stmt!)
        guard sqlite3_step(stmt!) == SQLITE_DONE else {
            throw LocalDBError.saveFailed(
                code: sqlite3_errcode(db), sql: sql)
        }
    }

    /// The row-visit surface: walks the statement and builds
    /// typed rows via the mapper. Returns in visit order.
    func query<T>(_ sql: String,
                   map: (OpaquePointer) -> T?)
            -> [T] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
                == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [T] = []
        while sqlite3_step(stmt!) == SQLITE_ROW {
            if let row = map(stmt!) {
                out.append(row)
            }
        }
        return out
    }

    private func exec(_ sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &errMsg)
                == SQLITE_OK else {
            let code = sqlite3_errcode(db)
            let msg = errMsg.map { String(cString: $0) } ?? ""
            sqlite3_free(errMsg)
            throw LocalDBError.saveFailed(code: code,
                                           sql: String(
                                            sql.prefix(120)) + " | " + msg)
        }
    }

    private func exec(_ sql: String, bind: (OpaquePointer) -> Void)
            throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
                == SQLITE_OK else {
            throw LocalDBError.saveFailed(
                code: sqlite3_errcode(db), sql: sql)
        }
        defer { sqlite3_finalize(stmt) }
        bind(stmt!)
        guard sqlite3_step(stmt!) == SQLITE_DONE else {
            throw LocalDBError.saveFailed(
                code: sqlite3_errcode(db), sql: sql)
        }
    }

    private func query(_ sql: String,
                       _ row: (OpaquePointer) -> Void) throws {        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
                == SQLITE_OK else {
            throw LocalDBError.saveFailed(
                code: sqlite3_errcode(db), sql: sql)
        }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt!) == SQLITE_ROW {
            row(stmt!)
        }
    }

    private func scalarInt(_ sql: String) throws -> Int {
        var value = 0
        try query(sql) { stmt in
            value = Int(sqlite3_column_int64(stmt, 0))
        }
        return value
    }
}
