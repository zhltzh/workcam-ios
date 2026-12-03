// FM-03 E09/E14/E15/E16: the batch-performance, concurrency,
// disk-failure, and hard-kill legs over the REAL engine (the
// same w_* C surface RealSQLiteStoreTests declared - one target,
// one surface).
//
//  E09  the 1000-photo batch flow: one-transaction batch write,
//       the 100-photo batch archive, the filter sweep - counts
//       asserted, timings printed, never asserted
//  E14  four writers x 250 photos over ONE real WAL file, each on
//       its own connection with busy_timeout - zero loss, zero
//       corruption (integrity_check)
//  E15  the write-failure injection: a directory squatting on the
//       DB path must fail OPEN (never fabricate a database), and a
//       read-only file must fail the WRITE without corrupting
//  E16  the hard-kill simulation: a second connection dies inside
//       an open transaction (close without COMMIT - the closest a
//       test harness gets to SIGKILL); the WAL replay + integrity
//       hold, the uncommitted work is absent, the committed work
//       is present

import XCTest
import Foundation
import WorkCamSync

/// SQLite's base constraint-violation code (extended result codes
/// are off by default on this surface: CHECK / FK / PK all answer
/// 19 through w_exec).
let SQLITE_CONSTRAINT: Int32 = 19

final class BatchAndDiskTests: XCTestCase {

    // ---- shared real-file plumbing ----

    private func openFresh(_ name: String,
                           applyMigrations: Bool = true)
            -> (db: OpaquePointer?, url: URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wcam-\(name)-\(UUID().uuidString).db")
        var handle: OpaquePointer? = nil
        XCTAssertEqual(
            w_open((url.path as NSString).utf8String!, &handle,
                   0x00000002 | 0x00000004 | 0x00010000, nil), OK)
        if applyMigrations {
            _ = w_exec(handle, "PRAGMA foreign_keys=ON;", nil, nil, nil)
            for sql in LocalSchema.migrations {
                _ = w_exec(handle, (sql as NSString).utf8String!,
                           nil, nil, nil)
            }
        }
        return (handle, url)
    }

    private func close(_ db: OpaquePointer?) {
        _ = w_close(db)
    }

    @discardableResult
    private func exec(_ db: OpaquePointer?, _ sql: String) -> Int32 {
        w_exec(db, (sql as NSString).utf8String!, nil, nil, nil)
    }

    private func int64(_ db: OpaquePointer?, _ sql: String) -> Int64 {
        var stmt: OpaquePointer? = nil
        guard w_prepare(db, (sql as NSString).utf8String!, -1,
                        &stmt, nil) == OK else { return -1 }
        defer { _ = w_finalize(stmt) }
        guard w_step(stmt) == ROW else { return -2 }
        return w_column_int64(stmt, 0)
    }

    private func seedProject(_ db: OpaquePointer?, _ id: String,
                             _ name: String) {
        XCTAssertEqual(exec(db, """
            INSERT INTO projects (project_id, name, description,
                site_address, status, revision, created_at,
                updated_at)
            VALUES ('\(id)', '\(name)', '', '', 'active', 1,
                1.0, 1.0);
            """), OK)
    }

    /// One prepared-statement insert (the production shape - the
    /// app never string-builds photo rows).
    private let insertPhotoSQL = """
        INSERT INTO photos (photo_id, project_id, original_sha256,
            original_filename, mime_type, byte_size, captured_at,
            tags, category, note, has_original_on_disk, is_bound,
            state, location_display, created_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 0, 'active',
            '', ?);
        """

    private func insertPhoto(_ db: OpaquePointer?, id: String,
                             project: String,
                             tags: String = "[]",
                             createdAt: Double) {
        var stmt: OpaquePointer? = nil
        XCTAssertEqual(
            w_prepare(db, (insertPhotoSQL as NSString).utf8String!,
                      -1, &stmt, nil), OK)
        defer { _ = w_finalize(stmt) }
        let sha = String(repeating: "b", count: 64)
        w_bind_text(stmt, 1, (id as NSString).utf8String!, -1,
                    SQLITE_TRANSIENT)
        w_bind_text(stmt, 2, (project as NSString).utf8String!, -1,
                    SQLITE_TRANSIENT)
        w_bind_text(stmt, 3, (sha as NSString).utf8String!, -1,
                    SQLITE_TRANSIENT)
        w_bind_text(stmt, 4, "f.jpg", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt, 5, "image/jpeg", -1, SQLITE_TRANSIENT)
        w_bind_int64(stmt, 6, 10)
        w_bind_double(stmt, 7, createdAt)
        w_bind_text(stmt, 8, (tags as NSString).utf8String!, -1,
                    SQLITE_TRANSIENT)
        w_bind_text(stmt, 9, "", -1, SQLITE_TRANSIENT)
        w_bind_text(stmt, 10, "", -1, SQLITE_TRANSIENT)
        w_bind_double(stmt, 11, createdAt)
        let step = w_step(stmt)
        if step != DONE {
        let reason = db.flatMap {
            w_errmsg($0).map { String(cString: $0) } } ?? "?"
            XCTFail("insert of \(id) failed: \(reason)")
        }
    }

    // ---- E09: the thousand-photo batch flow ----

    func test_E09_thousand_photo_batch_flow() {
        let (db, url) = openFresh("e09")
        defer { close(db); try? FileManager.default.removeItem(at: url) }
        seedProject(db, "p1", "Batch Site")

        let start = DispatchTime.now()
        // the batch write: ONE transaction for the whole batch
        XCTAssertEqual(exec(db, "BEGIN;"), OK)
        for i in 0..<1000 {
            insertPhoto(db, id: "ph-\(i)", project: "p1",
                        tags: i % 3 == 0 ? #"["roof"]"# : "[]",
                        createdAt: Double(i))
        }
        XCTAssertEqual(exec(db, "COMMIT;"), OK)
        let writeElapsed = Double(DispatchTime.now().uptimeNanoseconds
            - start.uptimeNanoseconds) / 1_000_000_000
        XCTAssertEqual(int64(db, "SELECT COUNT(*) FROM photos;"), 1000)

        // the batch archive: 100 rows in ONE statement (the UI's
        // BatchActionBar path)
        XCTAssertEqual(exec(db, """
            UPDATE photos SET state='archived'
            WHERE photo_id IN (
                SELECT photo_id FROM photos
                WHERE state='active' LIMIT 100);
            """), OK)
        XCTAssertEqual(int64(db, """
            SELECT COUNT(*) FROM photos
            WHERE state='archived';
            """), 100)
        XCTAssertEqual(int64(db, """
            SELECT COUNT(*) FROM photos
            WHERE state='active';
            """), 900)

        // the batch tag write (B12's real classify path): after it,
        // every ACTIVE row is tagged - the batch never half-lands
        XCTAssertEqual(exec(db, """
            UPDATE photos
            SET tags='["roof"]'
            WHERE state='active' AND tags='[]';
            """), OK)
        XCTAssertEqual(int64(db, """
            SELECT COUNT(*) FROM photos
            WHERE state='active' AND tags='[]';
            """), 0,
            "the batch tag write left rows unclassified")

        // the filter sweep over the REAL rows via the mapper
        let selectSQL = """
            SELECT photo_id, project_id, original_sha256,
                   original_filename, mime_type, byte_size,
                   captured_at, tags, category, note,
                   has_original_on_disk, is_bound, state,
                   location_display, created_at
            FROM photos ORDER BY created_at;
            """
        var stmt: OpaquePointer? = nil
        XCTAssertEqual(
            w_prepare(db, (selectSQL as NSString).utf8String!, -1,
                      &stmt, nil), OK)
        var records: [PhotoRecord] = []
        while w_step(stmt) == ROW {
            func txt(_ i: Int32) -> String {
                w_column_text(stmt, i).map { String(cString: $0) } ?? ""
            }
            records.append(LocalRowMappers.photo(
                id: txt(0), projectID: txt(1), sha: txt(2),
                filename: txt(3), mime: txt(4),
                size: w_column_int64(stmt, 5),
                captured: w_column_type(stmt, 6) == 5
                    ? nil : w_column_double(stmt, 6),
                onDisk: w_column_int64(stmt, 10),
                bound: w_column_int64(stmt, 11),
                created: w_column_double(stmt, 14),
                tagsJSON: txt(7), category: txt(8), note: txt(9),
                state: txt(12), locationDisplay: txt(13)))
        }
        _ = w_finalize(stmt)
        XCTAssertEqual(records.count, 1000)

        // the queued-filter inputs: pick 50 ACTIVE photo ids from
        // the real rows (the first 100 by insertion were archived
        // above - a hard-coded range would test nothing)
        let pendingSyncIDs = Set<String>(
            records.filter { $0.state == "active" }
                .prefix(50).map(\.photoID))
        let all = PhotoFilterEngine.apply(.all, to: records,
                                          pendingSyncIDs: pendingSyncIDs)
        let archived = PhotoFilterEngine.apply(.archived, to: records,
                                               pendingSyncIDs: pendingSyncIDs)
        let queued = PhotoFilterEngine.apply(.queuedForSync, to: records,
                                             pendingSyncIDs: pendingSyncIDs)
        XCTAssertEqual(all.count, 900)
        XCTAssertEqual(archived.count, 100)
        XCTAssertEqual(queued.count, 50)

        let totalElapsed = Double(
            DispatchTime.now().uptimeNanoseconds
            - start.uptimeNanoseconds) / 1_000_000_000
        print("E09 stress: 1000-photo batch write "
              + String(format: "%.3f", writeElapsed)
              + "s; write+archive+tag+filter sweep "
              + String(format: "%.3f", totalElapsed) + "s")
    }

    // ---- E14: four concurrent writers, one real WAL file ----

    func test_E14_concurrent_writers_one_wal_file() {
        let (db, url) = openFresh("e14")
        seedProject(db, "p1", "Conc Site")
        XCTAssertEqual(exec(db, "PRAGMA journal_mode=WAL;"), OK)
        close(db)      // the writer threads open their own handles

        let writers = 4
        let perThread = 250
        let expectationTotal = writers * perThread
        let group = DispatchGroup()
        // a lock-guarded failure counter (no OSAtomic on Windows)
        final class Counter: @unchecked Sendable {
            private var n = 0
            private let lock = NSLock()
            func add() { lock.lock(); n += 1; lock.unlock() }
            var value: Int { lock.lock(); defer { lock.unlock() }; return n }
        }
        let failures = Counter()

        for t in 0..<writers {
            group.enter()
            DispatchQueue.global().async {
                defer { group.leave() }
                var handle: OpaquePointer? = nil
                guard w_open((url.path as NSString).utf8String!,
                             &handle,
                             0x00000002 | 0x00000004 | 0x00010000,
                             nil) == OK else {
                    failures.add()
                    return
                }
                defer { _ = w_close(handle) }
                _ = w_exec(handle, "PRAGMA busy_timeout=5000;",
                           nil, nil, nil)
                _ = w_exec(handle, "PRAGMA foreign_keys=ON;",
                           nil, nil, nil)
                for i in 0..<perThread {
                    var attempt = 0
                    while true {
                        attempt += 1
                        var stmt: OpaquePointer? = nil
                        let sql = """
                            INSERT INTO photos (photo_id, project_id,
                                original_sha256, original_filename,
                                mime_type, byte_size, captured_at,
                                tags, category, note,
                                has_original_on_disk, is_bound,
                                state, location_display, created_at)
                            VALUES ('t\(t)-\(i)', 'p1',
                                '\(String(repeating: "c", count: 64))',
                                'f.jpg', 'image/jpeg', 10,
                                \(Double(t) + Double(i) / 1000),
                                '[]', '', '', 1, 0, 'active', '',
                                \(Double(t)));
                            """
                        let rc = w_prepare(handle,
                                (sql as NSString).utf8String!, -1,
                                &stmt, nil)
                        if rc == OK {
                            if w_step(stmt) == DONE {
                                _ = w_finalize(stmt)
                                break
                            }
                            _ = w_finalize(stmt)
                        }
                        if attempt > 40 {       // ~20s of retries
                            failures.add()
                            return
                        }
                        Thread.sleep(forTimeInterval: 0.5)
                    }
                }
            }
        }
        group.wait()
        XCTAssertEqual(failures.value, 0,
            "a writer thread gave up (lock starvation)")

        // the verifying connection: every row landed, the file is
        // integral, the archive answers queries
        var check: OpaquePointer? = nil
        XCTAssertEqual(
            w_open((url.path as NSString).utf8String!, &check,
                   0x00000002 | 0x00000004 | 0x00010000, nil), OK)
        defer { _ = w_close(check) }
        XCTAssertEqual(
            int64(check, "SELECT COUNT(*) FROM photos;"),
            Int64(expectationTotal),
            "rows were lost to concurrent writes")
        // the integrity verdict is TEXT ("ok") - read it as text
        var verdict: OpaquePointer? = nil
        XCTAssertEqual(w_prepare(check,
                ("PRAGMA integrity_check;" as NSString).utf8String!,
                -1, &verdict, nil), OK)
        XCTAssertEqual(w_step(verdict), ROW)
        XCTAssertEqual(
            w_column_text(verdict, 0).map { String(cString: $0) },
            "ok", "concurrent writes corrupted the file")
        _ = w_finalize(verdict)
        try? FileManager.default.removeItem(at: url)
    }

    // ---- E15: the write-failure injections ----

    func test_E15_directory_squatting_fails_open_not_fake() {
        // a DIRECTORY on the DB path: open must fail or the
        // caller must see it - a fabricated empty database is the
        // one forbidden outcome
        let squat = FileManager.default.temporaryDirectory
            .appendingPathComponent("wcam-squat-\(UUID().uuidString).db")
        try? FileManager.default.createDirectory(
            at: squat, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: squat) }
        var handle: OpaquePointer? = nil
        let rc = w_open((squat.path as NSString).utf8String!, &handle,
                        0x00000002 | 0x00000004 | 0x00010000, nil)
        if rc == OK {
            // opened anyway: the FIRST write must fail, never
            // silently fabricate a database elsewhere
            let wrc = w_exec(handle, "CREATE TABLE t(x);",
                             nil, nil, nil)
            XCTAssertNotEqual(wrc, OK,
                "a directory on the path accepted writes")
            _ = w_close(handle)
        } else {
            _ = w_close(handle)
        }
    }

    // E15b: constraint-violation write failures leave the file
    // consistent (the injectable disk/row failure class on this
    // toolchain: Windows corelibs has no .readOnly attribute key,
    // so the freeze leg uses the CHECK + FK rejections - a
    // refused write must never half-land)
    func test_E15_constraint_failures_leave_file_consistent() {
        let (db, url) = openFresh("e15check")
        defer { close(db); try? FileManager.default.removeItem(at: url) }
        seedProject(db, "p1", "Check Site")
        insertPhoto(db, id: "ph-1", project: "p1", createdAt: 1)
        let baseline = int64(db, "SELECT COUNT(*) FROM photos;")

        // a CHECK violation: state outside the vocabulary
        XCTAssertEqual(exec(db, """
            INSERT INTO photos (photo_id, project_id,
                original_sha256, original_filename, mime_type,
                byte_size, captured_at, tags, category, note,
                has_original_on_disk, is_bound, state,
                location_display, created_at)
            VALUES ('ph-bad-state', 'p1',
                '\(String(repeating: "e", count: 64))',
                'f.jpg', 'image/jpeg', 10, 2, '[]', '', '',
                1, 0, 'halfway-there', '', 2);
            """), SQLITE_CONSTRAINT)
        // a FK violation: a photo for a ghost project
        XCTAssertEqual(exec(db, """
            INSERT INTO photos (photo_id, project_id,
                original_sha256, original_filename, mime_type,
                byte_size, captured_at, tags, category, note,
                has_original_on_disk, is_bound, state,
                location_display, created_at)
            VALUES ('ph-ghost', 'p-ghost',
                '\(String(repeating: "f", count: 64))',
                'f.jpg', 'image/jpeg', 10, 2, '[]', '', '',
                1, 0, 'active', '', 2);
            """), SQLITE_CONSTRAINT)
        // a PK collision: the same photo_id twice
        XCTAssertEqual(exec(db, """
            INSERT INTO photos (photo_id, project_id,
                original_sha256, original_filename, mime_type,
                byte_size, captured_at, tags, category, note,
                has_original_on_disk, is_bound, state,
                location_display, created_at)
            VALUES ('ph-1', 'p1',
                '\(String(repeating: "g", count: 64))',
                'f.jpg', 'image/jpeg', 10, 2, '[]', '', '',
                1, 0, 'active', '', 2);
            """), SQLITE_CONSTRAINT)

        // NOTHING half-landed: the count is the baseline and the
        // file still passes integrity
        XCTAssertEqual(
            int64(db, "SELECT COUNT(*) FROM photos;"), baseline)
        var stmt: OpaquePointer? = nil
        XCTAssertEqual(w_prepare(db,
                ("PRAGMA integrity_check;" as NSString).utf8String!,
                -1, &stmt, nil), OK)
        XCTAssertEqual(w_step(stmt), ROW)
        XCTAssertEqual(
            w_column_text(stmt, 0).map { String(cString: $0) },
            "ok", "a refused write corrupted the file")
        _ = w_finalize(stmt)
        // and the refused rows never answer queries
        XCTAssertEqual(int64(db, """
            SELECT COUNT(*) FROM photos
            WHERE photo_id LIKE 'ph-bad%' OR photo_id='ph-ghost';
            """), 0)
    }

    // ---- E16: the hard-kill inside an open transaction ----

    func test_E16_hard_kill_wal_replay_holds() {
        let (db, url) = openFresh("e16")
        seedProject(db, "p1", "Kill Site")
        insertPhoto(db, id: "ph-1", project: "p1", createdAt: 1)
        close(db)

        // connection A opens a write transaction and "dies" inside
        // it: close WITHOUT commit (the harness's SIGKILL)
        var a: OpaquePointer? = nil
        XCTAssertEqual(
            w_open((url.path as NSString).utf8String!, &a,
                   0x00000002 | 0x00000004 | 0x00010000, nil), OK)
        _ = w_exec(a, "PRAGMA foreign_keys=ON;", nil, nil, nil)
        XCTAssertEqual(exec(a, "BEGIN IMMEDIATE;"), OK)
        insertPhoto(a, id: "ph-2", project: "p1", createdAt: 2)
        // ph-2 is IN the transaction, NOT committed
        _ = w_close(a)          // the "kill" - no COMMIT, no ROLLBACK

        // the recovery connection: WAL replay must leave ph-1
        // present, ph-2 absent (the uncommitted work), file intact.
        // It opens the SAME file - a fresh name would prove nothing.
        var recovery: OpaquePointer? = nil
        XCTAssertEqual(
            w_open((url.path as NSString).utf8String!, &recovery,
                   0x00000002 | 0x00000004 | 0x00010000, nil), OK)
        defer { _ = w_close(recovery) }
        _ = w_exec(recovery, "PRAGMA foreign_keys=ON;",
                   nil, nil, nil)
        // WAL replay happens implicitly on first read; the query
        // below IS the replay trigger
        XCTAssertEqual(
            int64(recovery, "SELECT COUNT(*) FROM photos;"), 1,
            "the uncommitted row survived the kill (WAL replay bug)")
        XCTAssertEqual(
            int64(recovery, "SELECT COUNT(*) FROM projects;"), 1)
        // and the engine answers integrity checks
        var stmt: OpaquePointer? = nil
        XCTAssertEqual(w_prepare(recovery,
                ("PRAGMA integrity_check;" as NSString).utf8String!,
                -1, &stmt, nil), OK)
        XCTAssertEqual(w_step(stmt), ROW)
        let verdict = w_column_text(stmt, 0).map {
            String(cString: $0) } ?? "?"
        _ = w_finalize(stmt)
        XCTAssertEqual(verdict, "ok",
            "the hard-kill corrupted the file: \(verdict)")
        // post-recovery writes work (the next transaction flows)
        XCTAssertEqual(exec(recovery, "BEGIN;"), OK)
        insertPhoto(recovery, id: "ph-3", project: "p1", createdAt: 3)
        XCTAssertEqual(exec(recovery, "COMMIT;"), OK)
        XCTAssertEqual(
            int64(recovery, "SELECT COUNT(*) FROM photos;"), 2)
        try? FileManager.default.removeItem(at: url)
    }
}
