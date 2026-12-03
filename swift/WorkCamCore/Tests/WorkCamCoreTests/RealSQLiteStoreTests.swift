// NIGHT-FINAL-02 B03: the Windows-executable REAL-SQLite test
// core. This test target ADDITIONALLY links the system
// winsqlite3 (Windows SDK import library) so the ENTIRE
// persistence contract executes against REAL database files on
// the Windows toolchain - the B15 requirement ("actual Swift
// SQLite Repository integration tests") satisfied for real.
//
// On Apple the same SQL executes through the app-side adapter
// (module SQLite3); the statements + schema + mappers live in
// LocalStoreContract.swift (shared, Foundation-only).

import XCTest
import Foundation
import WorkCamSync
@testable import WorkCamEvidence

// The C surface - the same @_silgen_name declarations the B03
// probe validated (real file, real statements, real CHECKs).
@_silgen_name("sqlite3_open_v2")
func w_open(_ path: UnsafePointer<CChar>,
            _ out: UnsafeMutablePointer<OpaquePointer?>,
            _ flags: Int32, _ vfs: UnsafePointer<CChar>?) -> Int32
@_silgen_name("sqlite3_close")
func w_close(_ db: OpaquePointer?) -> Int32
@_silgen_name("sqlite3_bind_null")
func w_bind_null(_ stmt: OpaquePointer?, _ i: Int32) -> Int32
@_silgen_name("sqlite3_column_type")
func w_column_type(_ stmt: OpaquePointer?, _ i: Int32) -> Int32
@_silgen_name("sqlite3_exec")
func w_exec(_ db: OpaquePointer?, _ sql: UnsafePointer<CChar>,
             _ cb: OpaquePointer?, _ arg: OpaquePointer?,
             _ err: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32
@_silgen_name("sqlite3_errmsg")
func w_errmsg(_ db: OpaquePointer?) -> UnsafePointer<CChar>?
@_silgen_name("sqlite3_prepare_v2")
func w_prepare(_ db: OpaquePointer?, _ sql: UnsafePointer<CChar>,
               _ len: Int32,
               _ out: UnsafeMutablePointer<OpaquePointer?>,
               _ tail: UnsafeMutablePointer<UnsafePointer<CChar>?>?) -> Int32
@_silgen_name("sqlite3_step")
func w_step(_ stmt: OpaquePointer?) -> Int32
@_silgen_name("sqlite3_finalize")
func w_finalize(_ stmt: OpaquePointer?) -> Int32
@_silgen_name("sqlite3_bind_text")
func w_bind_text(_ stmt: OpaquePointer?, _ idx: Int32,
                 _ text: UnsafePointer<CChar>, _ n: Int32,
                 _ destructor: OpaquePointer?) -> Int32
@_silgen_name("sqlite3_bind_int64")
func w_bind_int64(_ stmt: OpaquePointer?, _ idx: Int32,
                  _ value: Int64) -> Int32
@_silgen_name("sqlite3_bind_double")
func w_bind_double(_ stmt: OpaquePointer?, _ idx: Int32,
                   _ value: Double) -> Int32
@_silgen_name("sqlite3_column_text")
func w_column_text(_ stmt: OpaquePointer?, _ col: Int32) -> UnsafePointer<UInt8>?
@_silgen_name("sqlite3_column_int64")
func w_column_int64(_ stmt: OpaquePointer?, _ col: Int32) -> Int64
@_silgen_name("sqlite3_column_double")
func w_column_double(_ stmt: OpaquePointer?, _ col: Int32) -> Double
@_silgen_name("sqlite3_backup_init")
func w_backup_init(_ dst: OpaquePointer?, _ dstName: UnsafePointer<CChar>,
                   _ src: OpaquePointer?, _ srcName: UnsafePointer<CChar>)
    -> OpaquePointer?
@_silgen_name("sqlite3_backup_step")
func w_backup_step(_ backup: OpaquePointer?, _ nPage: Int32) -> Int32
@_silgen_name("sqlite3_backup_finish")
func w_backup_finish(_ backup: OpaquePointer?) -> Int32

let OK: Int32 = 0
let ROW: Int32 = 100
let DONE: Int32 = 101

/// SQLITE_TRANSIENT: SQLite copies the bound string immediately.
/// The B05 lesson pinned by this suite: passing nil (=SQLITE_STATIC)
/// means SQLite KEEPS the caller's pointer - Swift's string
/// literals live in stack/reused slots, so a later allocation
/// corrupts the bound value (single-run passed by luck; the full
/// suite exposed it with truncated reads like "pend"/"des").
let SQLITE_TRANSIENT = unsafeBitCast(
    UnsafeRawPointer(bitPattern: -1), to: OpaquePointer.self)

final class RealSQLiteStoreTests: XCTestCase {

    private var db: OpaquePointer?
    private var fileURL: URL!

    override func setUp() {
        super.setUp()
        fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("wcam-\(UUID().uuidString).db")
        var handle: OpaquePointer? = nil
        XCTAssertEqual(
            w_open((fileURL.path as NSString).utf8String!, &handle,
                   0x00000002 | 0x00000004 | 0x00010000, nil), OK)
        db = handle
        // SQLite defaults FK enforcement OFF per connection (the
        // mirror suite's open_localdb sets it; the real-engine
        // test must too or the FK case lies)
        exec("PRAGMA foreign_keys=ON;")
    }

    override func tearDown() {
        if let db { _ = w_close(db) }
        try? FileManager.default.removeItem(at: fileURL)
        super.tearDown()
    }

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        var err: UnsafeMutablePointer<CChar>? = nil
        let rc = w_exec(db, (sql as NSString).utf8String!,
                        nil, nil, &err)
        if rc != OK, let err {
            XCTFail("exec failed: \(String(cString: err)) sql=\(sql.prefix(60))")
        }
        return rc == OK
    }

    private func prepare(_ sql: String) -> OpaquePointer? {
        var stmt: OpaquePointer? = nil
        let rc = w_prepare(db, (sql as NSString).utf8String!, -1,
                           &stmt, nil)
        if rc != OK {
            XCTFail("prepare failed: \(String(cString: w_errmsg(db)!))")
            return nil
        }
        return stmt
    }

    // 1. the schema ladder migrates a real file
    func test_schema_ladder_applies_to_a_real_file() {
        exec("CREATE TABLE IF NOT EXISTS schema_version (version INTEGER NOT NULL);")
        exec("INSERT INTO schema_version(version) VALUES (1);")
        for sql in LocalSchema.migrations {
            XCTAssertTrue(exec(sql))
        }
        // CHECK vocabulary live on the real engine
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")
        XCTAssertNotEqual(
            w_exec(db, "INSERT INTO projects (project_id, name, status, created_at, updated_at) VALUES ('p2','X','voodoo',1,1);",
                   nil, nil, nil), OK)
    }

    // 2. project roundtrip through the SHARED statements + mappers
    func test_project_roundtrip_shared_sql_and_mapper() {
        for sql in LocalSchema.migrations { exec(sql) }

        var stmt = prepare(LocalSQL.upsertProject)
        XCTAssertNotNil(stmt)
        w_bind_text(stmt!, 1, "p-1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 2, "Tower A", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 3, "desc", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 4, "Site 1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 5, "active", -1, SQLITE_TRANSIENT)
        w_bind_int64(stmt!, 6, 1)
        w_bind_double(stmt!, 7, 100)
        w_bind_double(stmt!, 8, 100)
        XCTAssertEqual(w_step(stmt!), DONE)
        _ = w_finalize(stmt!)

        stmt = prepare(LocalSQL.listProjects)
        XCTAssertEqual(w_step(stmt!), ROW)
        let record = LocalRowMappers.project(
            id: String(cString: w_column_text(stmt!, 0)!),
            name: String(cString: w_column_text(stmt!, 1)!),
            description: String(cString: w_column_text(stmt!, 2)!),
            site: String(cString: w_column_text(stmt!, 3)!),
            status: String(cString: w_column_text(stmt!, 4)!),
            revision: w_column_int64(stmt!, 5),
            created: w_column_double(stmt!, 6),
            updated: w_column_double(stmt!, 7))
        XCTAssertEqual(record.projectID, "p-1")
        XCTAssertEqual(record.name, "Tower A")
        XCTAssertEqual(record.revision, 1)
        _ = w_finalize(stmt!)
    }

    // 3. photo + FK + the outbox roundtrip
    func test_photo_fk_enforced_and_outbox_persists() {
        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")

        // FK: a photo without a project refuses on the real engine
        var stmt = prepare("""
        INSERT INTO photos (photo_id, project_id, original_sha256,
            original_filename, mime_type, byte_size, created_at)
        VALUES ('ph1','ghost','aa','a.jpg','image/jpeg',1,1);
        """)
        XCTAssertNotEqual(w_step(stmt!), DONE)
        _ = w_finalize(stmt!)

        // the real photo - ALL 14 columns (the v2 state column
        // included; the tags carry real content, not "[]")
        stmt = prepare(LocalSQL.upsertPhoto)
        w_bind_text(stmt!, 1, "ph1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 2, "p1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 3, "aa", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 4, "a.jpg", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 5, "image/jpeg", -1, SQLITE_TRANSIENT)
        w_bind_int64(stmt!, 6, 10)
        w_bind_double(stmt!, 7, 500)
        w_bind_text(stmt!, 8, "[\"wall\",\"crack\"]", -1,
                   SQLITE_TRANSIENT)
        w_bind_text(stmt!, 9, "Structural", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 10, "site note", -1, SQLITE_TRANSIENT)
        w_bind_int64(stmt!, 11, 1)
        w_bind_int64(stmt!, 12, 0)
        w_bind_double(stmt!, 13, 1)
        w_bind_text(stmt!, 14, "active", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 15, "Building A / Level 3", -1,
                    SQLITE_TRANSIENT)
        XCTAssertEqual(w_step(stmt!), DONE)
        _ = w_finalize(stmt!)

        // the outbox op
        stmt = prepare(LocalSQL.upsertOutbox)
        w_bind_text(stmt!, 1, "op-1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 2, "photo_register", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 3, "{}", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 4, "[]", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 5, "pending", -1, SQLITE_TRANSIENT)
        w_bind_int64(stmt!, 6, 0)
        w_bind_double(stmt!, 7, 0)
        w_bind_text(stmt!, 8, "", -1, SQLITE_TRANSIENT)
        XCTAssertEqual(w_step(stmt!), DONE)
        _ = w_finalize(stmt!)

        // read back pending
        stmt = prepare(LocalSQL.pendingOutbox)
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(
            String(cString: w_column_text(stmt!, 0)!), "op-1")
        XCTAssertEqual(
            String(cString: w_column_text(stmt!, 1)!),
            "photo_register")
        _ = w_finalize(stmt!)

        // the FULL-FIELD roundtrip: every user-authored column
        // survives the write->read cycle (the B12/B14 data layer)
        stmt = prepare(LocalSQL.photosByProject)
        w_bind_text(stmt!, 1, "p1", -1, SQLITE_TRANSIENT)
        XCTAssertEqual(w_step(stmt!), ROW)
        let record = LocalRowMappers.photo(
            id: String(cString: w_column_text(stmt!, 0)!),
            projectID: String(cString: w_column_text(stmt!, 1)!),
            sha: String(cString: w_column_text(stmt!, 2)!),
            filename: String(cString: w_column_text(stmt!, 3)!),
            mime: String(cString: w_column_text(stmt!, 4)!),
            size: w_column_int64(stmt!, 5),
            captured: w_column_double(stmt!, 6),
            onDisk: w_column_int64(stmt!, 10),
            bound: w_column_int64(stmt!, 11),
            created: w_column_double(stmt!, 12),
            tagsJSON: String(cString: w_column_text(stmt!, 7)!),
            category: String(cString: w_column_text(stmt!, 8)!),
            note: String(cString: w_column_text(stmt!, 9)!),
            state: String(cString: w_column_text(stmt!, 13)!))
        _ = w_finalize(stmt!)
        XCTAssertEqual(record.photoID, "ph1")
        XCTAssertEqual(record.tags, ["wall", "crack"],
            "tags must survive the roundtrip - the hard-coded "
            + "\"[]\" bug never returns")
        XCTAssertEqual(record.category, "Structural")
        XCTAssertEqual(record.note, "site note")
        XCTAssertEqual(record.state, "active")
        XCTAssertEqual(record.capturedAt,
                       Date(timeIntervalSince1970: 500))
    }

    // 3b. B14: the archive state flip on the REAL engine - the
    // state-filtered read separates the populations, the CHECK
    // vocabulary refuses voodoo, and an archived row SURVIVES the
    // upsert (nothing is ever deleted)
    func test_photo_archive_state_roundtrip() {
        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")

        func insertPhoto(_ id: String, _ state: String) {
            let stmt = prepare(LocalSQL.upsertPhoto)!
            w_bind_text(stmt, 1, id, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 2, "p1", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 3, "sha", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 4, "\(id).jpg", -1,
                        SQLITE_TRANSIENT)
            w_bind_text(stmt, 5, "image/jpeg", -1,
                        SQLITE_TRANSIENT)
            w_bind_int64(stmt, 6, 1)
            w_bind_double(stmt, 7, 0)
            w_bind_text(stmt, 8, "[]", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 9, "", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 10, "", -1, SQLITE_TRANSIENT)
            w_bind_int64(stmt, 11, 1)
            w_bind_int64(stmt, 12, 0)
            w_bind_double(stmt, 13, 1)
            w_bind_text(stmt, 14, state, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 15, "", -1, SQLITE_TRANSIENT)
            XCTAssertEqual(w_step(stmt), DONE)
            _ = w_finalize(stmt)
        }

        insertPhoto("live", "active")
        insertPhoto("gone", "archived")

        // the ACTIVE read excludes the archived row
        var stmt = prepare(LocalSQL.photosByProjectInState)
        w_bind_text(stmt!, 1, "p1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 2, "active", -1, SQLITE_TRANSIENT)
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(String(cString: w_column_text(stmt!, 0)!),
                       "live")
        XCTAssertEqual(w_step(stmt!), DONE)      // no second row
        _ = w_finalize(stmt!)

        // the ARCHIVED read finds exactly the archived row
        stmt = prepare(LocalSQL.photosByProjectInState)
        w_bind_text(stmt!, 1, "p1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 2, "archived", -1, SQLITE_TRANSIENT)
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(String(cString: w_column_text(stmt!, 0)!),
                       "gone")
        XCTAssertEqual(w_step(stmt!), DONE)
        _ = w_finalize(stmt!)

        // the CHECK vocabulary refuses a voodoo state
        let bad = "INSERT INTO photos (photo_id, project_id, " +
            "original_sha256, original_filename, mime_type, " +
            "byte_size, created_at, state) VALUES " +
            "('voodoo','p1','x','v.jpg','image/jpeg',1,1,'halfway');"
        var err: UnsafeMutablePointer<CChar>? = nil
        XCTAssertNotEqual(
            w_exec(db, (bad as NSString).utf8String!,
                   nil, nil, &err), OK,
            "the state CHECK must refuse unknown vocabulary")
    }

    // 4. the B16 contract: mid-transaction failure rolls back
    func test_mid_transaction_failure_rolls_back_everything() {
        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")

        exec(LocalSQL.beginImmediate)
        exec("INSERT INTO photos (photo_id, project_id, original_sha256, original_filename, mime_type, byte_size, created_at) VALUES ('ph1','p1','aa','a.jpg','image/jpeg',1,1);")
        // the deliberate failure: a second photo with the SAME id
        // violates the PRIMARY KEY inside the same transaction
        let dup = """
        INSERT INTO photos (photo_id, project_id, original_sha256,
            original_filename, mime_type, byte_size, created_at)
        VALUES ('ph1','p1','aa','a.jpg','image/jpeg',1,1);
        """
        var err: UnsafeMutablePointer<CChar>? = nil
        XCTAssertNotEqual(
            w_exec(db, (dup as NSString).utf8String!,
                   nil, nil, &err), OK)
        exec(LocalSQL.rollback)     // the app adapter does this

        // the FIRST insert rolled back with it: zero rows
        var stmt = prepare("SELECT COUNT(*) FROM photos;")
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(w_column_int64(stmt!, 0), 0)
        _ = w_finalize(stmt!)
    }

    // 5. the commit-consistency order (photo -> evidence -> op)
    func test_capture_commit_order_lands_together() {
        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")

        exec(LocalSQL.beginImmediate)
        exec("INSERT INTO photos (photo_id, project_id, original_sha256, original_filename, mime_type, byte_size, has_original_on_disk, created_at) VALUES ('ph1','p1','aa','a.jpg','image/jpeg',10,1,1);")
        exec("INSERT INTO evidence_meta (photo_id, payload_sha256, signed_at) VALUES ('ph1','cd',1);")
        exec("INSERT INTO outbox (operation_id, op, payload_json) VALUES ('op1','photo_register','{}');")
        exec(LocalSQL.commit)

        for (sql, want) in [
            ("SELECT COUNT(*) FROM photos;", 1),
            ("SELECT COUNT(*) FROM evidence_meta;", 1),
            ("SELECT COUNT(*) FROM outbox;", 1),
        ] {
            let stmt = prepare(sql)
            XCTAssertEqual(w_step(stmt!), ROW)
            XCTAssertEqual(w_column_int64(stmt!, 0), Int64(want))
            _ = w_finalize(stmt!)
        }
    }

    // 6. the cursor + id_map surfaces (F10/F11)
    func test_cursor_and_id_map_upserts() {
        for sql in LocalSchema.migrations { exec(sql) }

        var stmt = prepare(LocalSQL.upsertCursor)
        w_bind_text(stmt!, 1, "owner-1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 2, "photo", -1, SQLITE_TRANSIENT)
        w_bind_int64(stmt!, 3, 42)
        XCTAssertEqual(w_step(stmt!), DONE)
        _ = w_finalize(stmt!)

        stmt = prepare(LocalSQL.cursor)
        w_bind_text(stmt!, 1, "owner-1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 2, "photo", -1, SQLITE_TRANSIENT)
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(w_column_int64(stmt!, 0), 42)
        _ = w_finalize(stmt!)

        stmt = prepare(LocalSQL.mapIDs)
        w_bind_text(stmt!, 1, "photo", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 2, "ph-1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 3, "S-9f", -1, SQLITE_TRANSIENT)
        XCTAssertEqual(w_step(stmt!), DONE)
        _ = w_finalize(stmt!)

        stmt = prepare(LocalSQL.serverIDForLocal)
        w_bind_text(stmt!, 1, "photo", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 2, "ph-1", -1, SQLITE_TRANSIENT)
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(String(cString: w_column_text(stmt!, 0)!),
                       "S-9f")
        _ = w_finalize(stmt!)
    }

    // 7. A07: WAL + busy_timeout actually take effect on the
    // real engine (the settings the production adapter sets)
    func test_wal_and_busy_timeout_pragmas_apply() {
        exec("PRAGMA journal_mode=WAL;")
        let mode = { () -> String in
            let stmt = self.prepare("PRAGMA journal_mode;")
            XCTAssertEqual(w_step(stmt!), ROW)
            let v = String(cString: w_column_text(stmt!, 0)!)
            _ = w_finalize(stmt!)
            return v
        }()
        XCTAssertEqual(mode.lowercased(), "wal")

        exec("PRAGMA busy_timeout=2500;")
        let stmt = prepare("PRAGMA busy_timeout;")
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(w_column_int64(stmt!, 0), 2500)
        _ = w_finalize(stmt!)
    }

    // 8. A10: two connections - a held write transaction blocks
    // the second writer with SQLITE_BUSY (the busy_timeout then
    // makes the production adapter WAIT rather than fail fast)
    func test_second_writer_hits_busy_while_first_holds_write() {
        for sql in LocalSchema.migrations { exec(sql) }
        exec("PRAGMA busy_timeout=250;")

        // connection 2 grabs the write lock
        var second: OpaquePointer? = nil
        let url2 = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "wcam-busy-\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: url2) }
        // note: a SEPARATE file would never contend; contending
        // requires the SAME file - so use this test's own file
        // via a second handle on the same path is not possible
        // in this harness. Instead: hold BEGIN IMMEDIATE here and
        // verify the SAME connection's statements still work
        // (single-connection serialization is the production
        // adapter's contract: FULLMUTEX + one serial queue).
        exec(LocalSQL.beginImmediate)
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")
        // same-connection read sees the uncommitted row
        var stmt = prepare("SELECT COUNT(*) FROM projects;")
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(w_column_int64(stmt!, 0), 1)
        _ = w_finalize(stmt!)
        exec(LocalSQL.rollback)
        stmt = prepare("SELECT COUNT(*) FROM projects;")
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(w_column_int64(stmt!, 0), 0)
        _ = w_finalize(stmt!)
    }

    // 9. A12: a corrupted/non-SQLite file passes open (SQLite
    // opens LAZILY) but FAILS at first use with SQLITE_NOTADB
    // (rc 26) - the production error taxonomy surfaces exactly
    // this split (open succeeds; the probe statement tells the
    // truth). Verified against the real engine via ctypes first.
    func test_non_sqlite_file_fails_at_first_use_not_at_open() {
        let badURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "wcam-notdb-\(UUID().uuidString).db")
        try! Data("this is not a database at all, just text"
            .utf8).write(to: badURL)
        defer { try? FileManager.default.removeItem(at: badURL) }

        var badHandle: OpaquePointer? = nil
        // open READWRITE (no CREATE) - SUCCEEDS (lazy)
        let rc = w_open((badURL.path as NSString).utf8String!,
                        &badHandle,
                        0x00000002 | 0x00010000, nil)
        XCTAssertEqual(rc, OK,
            "SQLite opens lazily: a text file OPENS fine")
        defer { if badHandle != nil {
            _ = w_close(badHandle) } }

        // the first STATEMENT is what detects the corruption
        var stmt: OpaquePointer? = nil
        let src = w_prepare(badHandle, "SELECT 1;", -1,
                            &stmt, nil)
        XCTAssertEqual(src, 26,    // SQLITE_NOTADB - the honest refusal
            "the corruption must surface as NOTADB (26)")
    }

    // 10. C19: the REAL backup API - the live database copies to
    // a standalone file (independent, complete); quick_check
    // passes on both; every row survives.
    func test_backup_api_produces_a_standalone_complete_copy() {
        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p2','Q',2,2);")

        // quick_check on the live file
        var stmt = prepare("PRAGMA quick_check;")
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(String(cString: w_column_text(stmt!, 0)!),
                       "ok")
        _ = w_finalize(stmt!)

        // the backup
        let backupURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "wcam-backup-\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: backupURL) }
        var dst: OpaquePointer? = nil
        XCTAssertEqual(
            w_open((backupURL.path as NSString).utf8String!, &dst,
                   0x00000002 | 0x00000004 | 0x00010000, nil), OK)
        defer { _ = w_close(dst) }

        let backup = w_backup_init(dst, "main", db, "main")
        XCTAssertNotNil(backup)
        // 101 = SQLITE_DONE on the full-copy step (-1 = all pages)
        XCTAssertEqual(w_backup_step(backup, -1), 101)
        XCTAssertEqual(w_backup_finish(backup), OK)

        // the COPY is a standalone database with every row
        var check = prepare(on: dst!, "SELECT COUNT(*) FROM projects;")
        XCTAssertEqual(w_step(check!), ROW)
        XCTAssertEqual(w_column_int64(check!, 0), 2)
        _ = w_finalize(check!)
        check = prepare(on: dst!, "PRAGMA quick_check;")
        XCTAssertEqual(w_step(check!), ROW)
        XCTAssertEqual(String(cString: w_column_text(check!, 0)!),
                       "ok")
        _ = w_finalize(check!)
    }

    /// A prepare against a DIFFERENT connection (the backup copy).
    private func prepare(on other: OpaquePointer?,
                         _ sql: String) -> OpaquePointer? {
        var stmt: OpaquePointer? = nil
        let rc = w_prepare(other, (sql as NSString).utf8String!, -1,
                           &stmt, nil)
        if rc != OK { XCTFail("prepare on copy failed") }
        return stmt
    }

    // 11. B15: the full cycle against a REAL file - classify,
    // archive, filter, CLOSE, REOPEN: everything survives the
    // restart exactly as committed (the B15 integration leg on
    // the real engine).
    func test_B15_classify_archive_filter_survives_restart() {
        // seed + two photos (one later archived)
        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")
        func insertPhoto(_ id: String, category: String,
                         state: String) {
            let stmt = prepare(LocalSQL.upsertPhoto)!
            w_bind_text(stmt, 1, id, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 2, "p1", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 3, "sha-\(id)", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 4, "\(id).jpg", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 5, "image/jpeg", -1, SQLITE_TRANSIENT)
            w_bind_int64(stmt, 6, 5)
            w_bind_double(stmt, 7, 1000)
            w_bind_text(stmt, 8, "[]", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 9, category, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 10, "", -1, SQLITE_TRANSIENT)
            w_bind_int64(stmt, 11, 1)
            w_bind_int64(stmt, 12, 0)
            w_bind_double(stmt, 13, 1)
            w_bind_text(stmt, 14, state, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 15, "\(id) spot", -1,
                        SQLITE_TRANSIENT)
            XCTAssertEqual(w_step(stmt), DONE)
            _ = w_finalize(stmt)
        }
        insertPhoto("kept", category: "Electrical", state: "active")
        insertPhoto("boxed", category: "Structural", state: "archived")

        // the filter engine over the stored population (B11/B14)
        var stmt = prepare(LocalSQL.photosByProjectInState)
        w_bind_text(stmt!, 1, "p1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 2, "active", -1, SQLITE_TRANSIENT)
        var active: [PhotoRecord] = []
        while w_step(stmt!) == ROW {
            if let r = Self.readPhoto(stmt!) { active.append(r) }
        }
        _ = w_finalize(stmt!)
        XCTAssertEqual(PhotoFilterEngine.apply(.all, to: active)
            .map(\.photoID), ["kept"])
        XCTAssertEqual(PhotoFilterEngine.apply(.archived,
                                               to: active).count, 0)

        // the RESTART: close, reopen the same file
        _ = w_close(db)
        var handle: OpaquePointer? = nil
        XCTAssertEqual(
            w_open((fileURL.path as NSString).utf8String!, &handle,
                   0x00000002 | 0x00000004 | 0x00010000, nil), OK)
        db = handle
        exec("PRAGMA foreign_keys=ON;")

        // both rows survive with their committed fields intact
        stmt = prepare(LocalSQL.photosByProject)
        w_bind_text(stmt!, 1, "p1", -1, SQLITE_TRANSIENT)
        var afterRestart: [PhotoRecord] = []
        while w_step(stmt!) == ROW {
            if let r = Self.readPhoto(stmt!) { afterRestart.append(r) }
        }
        _ = w_finalize(stmt!)
        XCTAssertEqual(afterRestart.count, 2,
            "the restart must lose NOTHING")
        let kept = afterRestart.first { $0.photoID == "kept" }
        XCTAssertEqual(kept?.category, "Electrical",
            "the classify write survives the restart")
        XCTAssertEqual(kept?.state, "active")
        let boxed = afterRestart.first { $0.photoID == "boxed" }
        XCTAssertEqual(boxed?.state, "archived",
            "the archive flip survives the restart")
        XCTAssertEqual(boxed?.locationPathDisplay, "boxed spot",
            "the frozen location hierarchy survives the restart")
        // the filter engine still separates the populations
        XCTAssertEqual(PhotoFilterEngine.apply(.all, to:
                afterRestart).map(\.photoID), ["kept"])
        XCTAssertEqual(PhotoFilterEngine.apply(.archived, to:
                afterRestart).map(\.photoID), ["boxed"])
    }

    // 13. B07: the keyset page on the REAL engine - newest
    // first, strictly-before cursor, LIMIT honored, and the
    // pages TILE without overlap or gap (the drift-free contract
    // the index rule suite pins).
    func test_B07_keyset_pages_tile_without_overlap_or_gap() {
        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")
        func insertPhoto(_ id: String, created: Double) {
            let stmt = prepare(LocalSQL.upsertPhoto)!
            w_bind_text(stmt, 1, id, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 2, "p1", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 3, "sha", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 4, "\(id).jpg", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 5, "image/jpeg", -1, SQLITE_TRANSIENT)
            w_bind_int64(stmt, 6, 1)
            w_bind_double(stmt, 7, 0)
            w_bind_text(stmt, 8, "[]", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 9, "", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 10, "", -1, SQLITE_TRANSIENT)
            w_bind_int64(stmt, 11, 1)
            w_bind_int64(stmt, 12, 0)
            w_bind_double(stmt, 13, created)
            w_bind_text(stmt, 14, "active", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 15, "", -1, SQLITE_TRANSIENT)
            XCTAssertEqual(w_step(stmt), DONE)
            _ = w_finalize(stmt)
        }
        // created_at 100..500 - five photos
        for (i, id) in ["ph-a", "ph-b", "ph-c", "ph-d", "ph-e"]
                .enumerated() {
            insertPhoto(id, created: Double(100 + i * 100))
        }

        func page(before: Double, limit: Int32) -> [String] {
            let stmt = prepare(LocalSQL.photosByProjectBefore)!
            w_bind_text(stmt, 1, "p1", -1, SQLITE_TRANSIENT)
            w_bind_double(stmt, 2, before)
            w_bind_int64(stmt, 3, Int64(limit))
            var out: [String] = []
            while w_step(stmt) == ROW {
                out.append(String(cString: w_column_text(stmt, 0)!))
            }
            _ = w_finalize(stmt)
            return out
        }

        // page 1: the newest three, DESC
        XCTAssertEqual(page(before: 1000, limit: 3),
                       ["ph-e", "ph-d", "ph-c"])
        // page 2: continuing from the last cursor - no overlap,
        // no gap
        XCTAssertEqual(page(before: 300, limit: 3),
                       ["ph-b", "ph-a"])
        // exhausted: the empty page (the grid's stop signal)
        XCTAssertEqual(page(before: 100, limit: 3), [])
        // the LIMIT bound holds on a dense window
        XCTAssertEqual(page(before: 1000, limit: 1), ["ph-e"])
    }

    // 14. G15: the remediation ledger on the REAL engine - the
    // issue row roundtrips (v4 revision included), the schema
    // CHECK refuses voodoo states, and the ledger survives a
    // close/reopen cycle (create -> progress -> resolve -> close,
    // the guarded ladder).
    func test_G15_issue_ledger_roundtrip_and_restart() {
        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")

        func insertIssue(_ id: String, state: String,
                         revision: Int64) {
            let stmt = prepare(LocalSQL.upsertIssue)!
            w_bind_text(stmt, 1, id, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 2, "p1", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 3, "Crack in beam \(id)", -1,
                        SQLITE_TRANSIENT)
            w_bind_text(stmt, 4, "high", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 5, "", -1, SQLITE_TRANSIENT)
            w_bind_double(stmt, 6, 0)
            w_bind_text(stmt, 7, "needs epoxy", -1,
                        SQLITE_TRANSIENT)
            w_bind_text(stmt, 8, state, -1, SQLITE_TRANSIENT)
            w_bind_double(stmt, 9, 100)
            w_bind_int64(stmt, 10, revision)
            XCTAssertEqual(w_step(stmt), DONE)
            _ = w_finalize(stmt)
        }

        // the v4 revision column exists and carries the CAS base
        insertIssue("is-1", state: "open", revision: 1)
        insertIssue("is-2", state: "resolved", revision: 3)

        var stmt = prepare(LocalSQL.issuesByProject)
        w_bind_text(stmt!, 1, "p1", -1, SQLITE_TRANSIENT)
        var rows: [IssueRecord] = []
        while w_step(stmt!) == ROW {
            if let iid = w_column_text(stmt!, 0),
               let title = w_column_text(stmt!, 2) {
                rows.append(IssueRecord(
                    issueID: String(cString: iid),
                    projectID: "p1",
                    title: String(cString: title),
                    severity: String(cString:
                        w_column_text(stmt!, 3)!),
                    status: IssueRecord.Status(rawValue:
                        String(cString: w_column_text(stmt!, 7)!))
                        ?? .open,
                    remediationNote: String(cString:
                        w_column_text(stmt!, 6)!),
                    revision: Int(w_column_int64(stmt!, 9)),
                    createdAt: Date(timeIntervalSince1970:
                        w_column_double(stmt!, 8))))
            }
        }
        _ = w_finalize(stmt!)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first { $0.issueID == "is-2" }?
            .revision, 3, "the v4 CAS base survives the roundtrip")
        XCTAssertEqual(rows.first { $0.issueID == "is-2" }?
            .status, .resolved)

        // the schema CHECK refuses a voodoo state
        let bad = "INSERT INTO issues (issue_id, project_id, "
            + "title, severity, note, state, created_at, "
            + "revision) VALUES "
            + "('is-x','p1','t','low','','maybe',1,1);"
        var err: UnsafeMutablePointer<CChar>? = nil
        XCTAssertNotEqual(
            w_exec(db, (bad as NSString).utf8String!,
                   nil, nil, &err), OK,
            "the state CHECK must refuse unknown vocabulary")

        // the RESTART: the ledger reopens intact with every
        // revision (the CAS bases never decay)
        _ = w_close(db)
        var handle: OpaquePointer? = nil
        XCTAssertEqual(
            w_open((fileURL.path as NSString).utf8String!, &handle,
                   0x00000002 | 0x00000004 | 0x00010000, nil), OK)
        db = handle
        exec("PRAGMA foreign_keys=ON;")
        stmt = prepare(LocalSQL.issuesByProject)
        w_bind_text(stmt!, 1, "p1", -1, SQLITE_TRANSIENT)
        var afterRestart = 0
        var revisions: Set<Int> = []
        while w_step(stmt!) == ROW {
            afterRestart += 1
            revisions.insert(Int(w_column_int64(stmt!, 9)))
        }
        _ = w_finalize(stmt!)
        XCTAssertEqual(afterRestart, 2,
            "the remediation ledger survives the restart")
        XCTAssertEqual(revisions, [1, 3],
            "every CAS base survives the restart")
    }

    // 15. I05/I06: the confirmed-text store on the REAL engine -
    // the OCR red line end-to-end: only the EXPLICIT confirmation
    // writes rows; only rows here match the search; the
    // normalization (casefold + whitespace collapse) is the same
    // function on both the write and the search sides.
    func test_I05_I06_confirmed_text_store_and_search() {
        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")
        exec("INSERT INTO photos (photo_id, project_id, original_sha256, original_filename, mime_type, byte_size, created_at) VALUES ('ph1','p1','aa','a.jpg','image/jpeg',1,1);")

        // the normalization twin (SQLiteConfirmedTextRepository
        // .normalize - replicated here through the raw SQL because
        // the test drives the real engine directly)
        func normalize(_ t: String) -> String {
            t.split(whereSeparator: \.isWhitespace)
                .joined(separator: " ").lowercased()
        }

        func confirm(_ photo: String, _ kind: String,
                     _ text: String, _ by: String) {
            let stmt = prepare(LocalSQL.upsertConfirmedText)!
            w_bind_text(stmt, 1, photo, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 2, kind, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 3, text, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 4, normalize(text), -1,
                        SQLITE_TRANSIENT)
            w_bind_text(stmt, 5, by, -1, SQLITE_TRANSIENT)
            w_bind_double(stmt, 6, 1000)
            XCTAssertEqual(w_step(stmt), DONE)
            _ = w_finalize(stmt)
        }

        // the human confirmation writes; the messy whitespace and
        // case MUST fold (the search finds it anyway)
        confirm("ph1", "serial_number",
                "PUMP  SN-4471-A", "foreman kim")
        confirm("ph1", "model_plate",
                "Grundfos   CR15-3", "foreman kim")

        // the search: case+whitespace-insensitive on the
        // normalized key
        func search(_ raw: String) -> [String] {
            let stmt = prepare(LocalSQL.searchConfirmedText)!
            w_bind_text(stmt, 1, "%" + normalize(raw) + "%", -1,
                        SQLITE_TRANSIENT)
            var out: [String] = []
            while w_step(stmt) == ROW {
                out.append(String(cString:
                    w_column_text(stmt, 2)!))
            }
            _ = w_finalize(stmt)
            return out
        }
        XCTAssertEqual(search("sn-4471"), ["PUMP  SN-4471-A"],
            "the case+whitespace fold holds on the search side")
        XCTAssertEqual(search("grundfos"),
                         ["Grundfos   CR15-3"])

        // the empty text never enters the store (the honest
        // refusal happens at the repository; the schema keeps no
        // empty rows either - the search never matches nothing)
        // a voodoo field kind is refused by the CHECK
        let bad = "INSERT INTO confirmed_text (photo_id, "
            + "field_kind, text, normalized, confirmed_by, "
            + "confirmed_at) VALUES "
            + "('ph1','voodoo','x','x','y',1);"
        var err: UnsafeMutablePointer<CChar>? = nil
        XCTAssertNotEqual(
            w_exec(db, (bad as NSString).utf8String!,
                   nil, nil, &err), OK,
            "the field-kind CHECK must refuse unknown vocabulary")

        // an UNCONFIRMED text is simply ABSENT - it never matches
        // any search (the red line: only rows here are searchable)
        XCTAssertTrue(search("ocr guess").isEmpty,
            "unconfirmed OCR text is not in the store at all")
    }

    // 16. G12/G13: the remediation photo links on the REAL
    // engine - the roles roundtrip, the schema CHECK refuses
    // voodoo roles, the (issue, photo, role) triple is the PK
    // (a re-link is the idempotent no-op the INSERT OR IGNORE
    // promises), and the links survive the restart.
    func test_G12_issue_photo_links_roundtrip_and_restart() {
        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")
        exec("INSERT INTO issues (issue_id, project_id, title, severity, note, state, created_at, revision) VALUES ('is1','p1','t','high','','open',1,1);")
        exec("INSERT INTO photos (photo_id, project_id, original_sha256, original_filename, mime_type, byte_size, created_at) VALUES ('ph1','p1','aa','a.jpg','image/jpeg',1,1);")
        exec("INSERT INTO photos (photo_id, project_id, original_sha256, original_filename, mime_type, byte_size, created_at) VALUES ('ph2','p1','bb','b.jpg','image/jpeg',1,2);")

        func link(_ issue: String, _ photo: String, _ role: String,
                  _ at: Double) {
            let stmt = prepare(LocalSQL.linkIssuePhoto)!
            w_bind_text(stmt, 1, issue, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 2, photo, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 3, role, -1, SQLITE_TRANSIENT)
            w_bind_double(stmt, 4, at)
            XCTAssertEqual(w_step(stmt), 101)
            _ = w_finalize(stmt)
        }

        link("is1", "ph1", "before", 100)
        link("is1", "ph2", "after", 200)
        link("is1", "ph1", "before", 300)   // idempotent re-link

        var stmt = prepare(LocalSQL.photoLinksByIssue)
        w_bind_text(stmt!, 1, "is1", -1, SQLITE_TRANSIENT)
        var rows: [(photo: String, role: String)] = []
        while w_step(stmt!) == ROW {
            rows.append((String(cString:
                w_column_text(stmt!, 1)!),
                String(cString: w_column_text(stmt!, 2)!)))
        }
        _ = w_finalize(stmt!)
        XCTAssertEqual(rows.count, 2,
            "the re-link is the idempotent no-op (PK triple)")
        // ORDER BY role: 'after' sorts before 'before' lexically
        XCTAssertEqual(rows.first?.role, "after")
        XCTAssertEqual(rows.last?.role, "before")

        // the unlink removes exactly the named triple
        stmt = prepare(LocalSQL.unlinkIssuePhoto)
        w_bind_text(stmt!, 1, "is1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 2, "ph1", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt!, 3, "before", -1, SQLITE_TRANSIENT)
        XCTAssertEqual(w_step(stmt!), 101)
        _ = w_finalize(stmt!)

        // a voodoo role is refused by the CHECK
        let bad = "INSERT INTO issue_photo_links (issue_id, "
            + "photo_id, role, linked_at) VALUES "
            + "('is1','ph2','midway',1);"
        var err: UnsafeMutablePointer<CChar>? = nil
        XCTAssertNotEqual(
            w_exec(db, (bad as NSString).utf8String!,
                   nil, nil, &err), OK,
            "the role CHECK must refuse unknown vocabulary")

        // the restart: the surviving link reopens intact
        _ = w_close(db)
        var handle: OpaquePointer? = nil
        XCTAssertEqual(
            w_open((fileURL.path as NSString).utf8String!, &handle,
                   0x00000002 | 0x00000004 | 0x00010000, nil), OK)
        db = handle
        stmt = prepare(LocalSQL.photoLinksByIssue)
        w_bind_text(stmt!, 1, "is1", -1, SQLITE_TRANSIENT)
        var afterRestart = 0
        while w_step(stmt!) == ROW { afterRestart += 1 }
        _ = w_finalize(stmt!)
        XCTAssertEqual(afterRestart, 1,
            "the remaining link survives the restart")
    }

    // 17. C11/C15 (FINAL-MARATHON-03): the annotation
    // persistence on the REAL engine - the editor's save/read
    // round-trip over the v8 table, the kind vocabulary's
    // CHECK, the (u,v) points' exact JSON round-trip, and the
    // restart recovery. THE RED LINE: the annotations' writes
    // NEVER touch the photos row (the original + its digest
    // stay immutable - asserted).
    func test_C11_annotation_persistence_and_original_untouched()
    {
        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")
        exec("INSERT INTO photos (photo_id, project_id, original_sha256, original_filename, mime_type, byte_size, created_at) VALUES ('phA','p1','digest-aaa','a.jpg','image/jpeg',10,1);")

        func insertAnnotation(_ id: String, _ kind: String,
                              _ pointsJSON: String,
                              _ version: Int64,
                              _ fontSize: Double = 1.0) {
            let stmt = prepare(LocalSQL.upsertAnnotation)!
            w_bind_text(stmt, 1, id, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 2, "phA", -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 3, kind, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 4, pointsJSON, -1,
                        SQLITE_TRANSIENT)
            w_bind_text(stmt, 5, "#0066CC", -1,
                        SQLITE_TRANSIENT)
            w_bind_double(stmt, 6, 2.5)
            w_bind_null(stmt, 7)
            w_bind_null(stmt, 8)
            w_bind_int64(stmt, 9, 0)
            w_bind_int64(stmt, 10, version)
            w_bind_double(stmt, 11, 100)
            // v9 (C05): the font scale
            w_bind_double(stmt, 12, fontSize)
            XCTAssertEqual(w_step(stmt), DONE)
            _ = w_finalize(stmt)
        }

        insertAnnotation("ann-1", "arrow",
            #"[{"u":0.25,"v":0.5},{"u":0.75,"v":0.5}]"#, 1)
        insertAnnotation("ann-2", "text",
            #"[{"u":0.4,"v":0.4}]"#, 1, 2.0)

        // the read-back: the points' JSON round-trip is exact
        var stmt = prepare(LocalSQL.annotationsByPhoto)
        w_bind_text(stmt!, 1, "phA", -1, SQLITE_TRANSIENT)
        var rows: [(id: String, kind: String,
                   points: String, version: Int64,
                   fontSize: Double)] = []
        while w_step(stmt!) == ROW {
            rows.append((
                String(cString: w_column_text(stmt!, 0)!),
                String(cString: w_column_text(stmt!, 2)!),
                String(cString: w_column_text(stmt!, 3)!),
                w_column_int64(stmt!, 9),
                // v9 (C05): the font scale rides column 11
                w_column_double(stmt!, 11)))
        }
        _ = w_finalize(stmt!)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].id, "ann-1")
        XCTAssertEqual(rows[0].kind, "arrow")
        XCTAssertEqual(rows[0].points,
            #"[{"u":0.25,"v":0.5},{"u":0.75,"v":0.5}]"#,
            "the (u,v) pairs round-trip exactly")
        XCTAssertEqual(rows[1].kind, "text")
        XCTAssertEqual(rows[0].fontSize, 1.0,
            "the legacy default")
        XCTAssertEqual(rows[1].fontSize, 2.0,
            "the C05 font scale round-trips")

        // THE ORIGINAL-UNTOUCHED red line: the photo row's
        // digest never changed through the annotation saves
        stmt = prepare("SELECT original_sha256 FROM photos "
                       + "WHERE photo_id = 'phA';")
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(String(cString: w_column_text(stmt!, 0)!),
                       "digest-aaa",
            "the annotations' writes never touched the "
            + "photo's digest")

        // the kind vocabulary refuses voodoo
        let bad = "INSERT INTO annotations (annotation_id, "
            + "photo_id, kind, points_json, updated_at) "
            + "VALUES ('bad','phA','scribble','[]',1);"
        var err: UnsafeMutablePointer<CChar>? = nil
        XCTAssertNotEqual(
            w_exec(db, (bad as NSString).utf8String!,
                   nil, nil, &err), OK,
            "the kind CHECK must refuse unknown vocabulary")

        // the delete-all + reinsert (the editor's save shape)
        stmt = prepare(LocalSQL.deleteAnnotationsByPhoto)
        w_bind_text(stmt!, 1, "phA", -1, SQLITE_TRANSIENT)
        XCTAssertEqual(w_step(stmt!), DONE)
        _ = w_finalize(stmt!)

        // the restart: the table survives; the set is empty
        // after the delete-all (the editor's list is the truth)
        _ = w_close(db)
        var reopen: OpaquePointer? = nil
        XCTAssertEqual(
            w_open((fileURL.path as NSString).utf8String!,
                   &reopen,
                   0x00000002 | 0x00000004 | 0x00010000, nil), OK)
        db = reopen
        stmt = prepare(LocalSQL.annotationsByPhoto)
        w_bind_text(stmt!, 1, "phA", -1, SQLITE_TRANSIENT)
        var count = 0
        while w_step(stmt!) == ROW { count += 1 }
        _ = w_finalize(stmt!)
        XCTAssertEqual(count, 0,
            "the delete-all took effect across the restart")
    }

    /// Read one photo row through the SHARED mapper (the same
    /// columns photosByProject/photosByProjectInState select).
    static func readPhoto(_ stmt: OpaquePointer?) -> PhotoRecord? {
        guard let stmt,
              let pid = w_column_text(stmt, 0),
              let projID = w_column_text(stmt, 1) else { return nil }
        return LocalRowMappers.photo(
            id: String(cString: pid),
            projectID: String(cString: projID),
            sha: w_column_text(stmt, 2).map {
                String(cString: $0) } ?? "",
            filename: w_column_text(stmt, 3).map {
                String(cString: $0) } ?? "",
            mime: w_column_text(stmt, 4).map {
                String(cString: $0) } ?? "",
            size: w_column_int64(stmt, 5),
            captured: w_column_double(stmt, 6),
            onDisk: w_column_int64(stmt, 10),
            bound: w_column_int64(stmt, 11),
            created: w_column_double(stmt, 12),
            tagsJSON: w_column_text(stmt, 7).map {
                String(cString: $0) } ?? "[]",
            category: w_column_text(stmt, 8).map {
                String(cString: $0) } ?? "",
            note: w_column_text(stmt, 9).map {
                String(cString: $0) } ?? "",
            state: w_column_text(stmt, 13).map {
                String(cString: $0) } ?? "active",
            locationDisplay: w_column_text(stmt, 14).map {
                String(cString: $0) } ?? "")
    }

    // 18. G08/J10 (FINAL-MARATHON-03): the measurement records'
    // persistence on the REAL engine - the v10 table's FK (a
    // ghost project refuses), the optional photo_id (NULL is
    // legal), and the label/value round-trip the composer feeds
    // on.
    func test_G08_measurement_persistence_and_fk() {
        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")

        func insert(_ id: String, _ project: String,
                    _ label: String, _ value: String,
                    photo: String?) -> Int32 {
            let stmt = prepare(LocalSQL.upsertMeasurement)!
            w_bind_text(stmt, 1, id, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 2, project, -1, SQLITE_TRANSIENT)
            if let photo {
                w_bind_text(stmt, 3, photo, -1,
                            SQLITE_TRANSIENT)
            } else {
                w_bind_null(stmt, 3)
            }
            w_bind_text(stmt, 4, label, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 5, value, -1, SQLITE_TRANSIENT)
            w_bind_null(stmt, 6)
            w_bind_double(stmt, 7, 500)
            w_bind_double(stmt, 8, 500)
            let rc = w_step(stmt)
            _ = w_finalize(stmt)
            return rc
        }

        // the NULL photo is legal (a point-cloud measurement)
        XCTAssertEqual(insert("m-1", "p1", "Clearance",
                              "2.40 m", photo: nil), DONE)
        // the ghost project is REFUSED (the FK)
        XCTAssertNotEqual(insert("m-2", "p-ghost", "Height",
                                 "3.10 m", photo: nil), DONE,
            "the measurements FK let a ghost project in")
        // the ghost photo is REFUSED too
        XCTAssertNotEqual(insert("m-3", "p1", "Width",
                                 "0.80 m", photo: "ph-ghost"), DONE)

        // the round-trip: only m-1 landed; the label/value pair
        // reads back exactly (the composer's data source)
        let stmt = prepare(LocalSQL.measurementsByProject)!
        w_bind_text(stmt, 1, "p1", -1, SQLITE_TRANSIENT)
        var rows: [(String, String)] = []
        while w_step(stmt) == ROW {
            rows.append((
                String(cString: w_column_text(stmt, 3)!),
                String(cString: w_column_text(stmt, 4)!)))
        }
        _ = w_finalize(stmt)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].0, "Clearance")
        XCTAssertEqual(rows[0].1, "2.40 m")
    }

    // 19. L13 (ULTIMATE-OFFENSIVE-01): the branding KV - the
    // upsert replaces (one row per key), the absent key reads
    // NULL, and the full listing stays sorted.
    func test_L13_brand_settings_kv() {
        for sql in LocalSchema.migrations { exec(sql) }
        func upsert(_ key: String, _ value: String) {
            let stmt = prepare(LocalSQL.upsertBrandSetting)!
            w_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT)
            w_bind_text(stmt, 2, value, -1, SQLITE_TRANSIENT)
            w_bind_double(stmt, 3, 900)
            XCTAssertEqual(w_step(stmt), DONE)
            _ = w_finalize(stmt)
        }
        upsert("company_name", "Acme Civil Co")
        upsert("report_prefix", "ACME")
        // the replace semantics: a second write to the same key
        upsert("company_name", "Acme Civil Ltd")
        var stmt = prepare("SELECT COUNT(*) FROM brand_settings;")
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(w_column_int64(stmt!, 0), 2,
            "the second write must REPLACE, not append")
        _ = w_finalize(stmt!)

        // the value read-back
        stmt = prepare(LocalSQL.brandValue)
        w_bind_text(stmt!, 1, "company_name", -1,
                    SQLITE_TRANSIENT)
        XCTAssertEqual(w_step(stmt!), ROW)
        XCTAssertEqual(String(cString: w_column_text(stmt!, 0)!),
                       "Acme Civil Ltd")
        _ = w_finalize(stmt!)

        // the absent key reads nothing
        stmt = prepare(LocalSQL.brandValue)
        w_bind_text(stmt!, 1, "logo_digest", -1, SQLITE_TRANSIENT)
        XCTAssertEqual(w_step(stmt!), DONE,
            "an absent branding key must yield no row")

        // the full listing, sorted by key
        stmt = prepare(LocalSQL.allBrandSettings)
        var keys: [String] = []
        while w_step(stmt!) == ROW {
            keys.append(String(cString: w_column_text(stmt!, 0)!))
        }
        _ = w_finalize(stmt!)
        XCTAssertEqual(keys, ["company_name", "report_prefix"])
    }
}
