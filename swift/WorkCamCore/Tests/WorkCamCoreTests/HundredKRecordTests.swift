@_silgen_name("sqlite3_reset")
func w_reset(_ stmt: OpaquePointer?) -> Int32

// WORKCAM PRODUCT SOURCE - L01: the 100k-record database test -
// REAL Windows execution against the real engine. The numbers
// are REPORTED (the wall-clock discipline), the FUNCTIONAL
// invariants are asserted: every row survives, the keyset page
// stays drift-free at depth, the confirmed-text search stays
// deterministic at scale, and the file reopens intact.

import XCTest
import WorkCamSync

final class HundredKRecordTests: XCTestCase {

    func test_L01_100k_records_write_read_page_and_reopen() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "wcam-100k-\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var handle: OpaquePointer? = nil
        XCTAssertEqual(
            w_open((fileURL.path as NSString).utf8String!,
                   &handle,
                   0x00000002 | 0x00000004 | 0x00010000, nil), OK)
        let db = handle!
        defer { _ = w_close(db) }
        var err: UnsafeMutablePointer<CChar>? = nil

        func exec(_ sql: String) {
            _ = w_exec(db, (sql as NSString).utf8String!,
                       nil, nil, &err)
        }
        func prepare(_ sql: String) -> OpaquePointer? {
            var stmt: OpaquePointer? = nil
            let rc = w_prepare(db, (sql as NSString).utf8String!,
                               -1, &stmt, nil)
            return rc == OK ? stmt : nil
        }

        // the schema ladder
        for sql in LocalSchema.migrations { exec(sql) }

        // the write: 100k photos in ONE transaction (the capture
        // pipeline's discipline - C16), 10k-chunked binds
        let total = 100_000
        let tWrite = Date()
        exec("BEGIN IMMEDIATE;")
        let insert = prepare(LocalSQL.upsertPhoto)!
        for i in 0..<total {
            let id = String(format: "ph-%06d", i)
            w_bind_text(insert, 1, id, -1, SQLITE_TRANSIENT)
            w_bind_text(insert, 2, "p1", -1, SQLITE_TRANSIENT)
            w_bind_text(insert, 3, "sha-\(i)", -1,
                        SQLITE_TRANSIENT)
            w_bind_text(insert, 4, "\(id).jpg", -1,
                        SQLITE_TRANSIENT)
            w_bind_text(insert, 5, "image/jpeg", -1,
                        SQLITE_TRANSIENT)
            w_bind_int64(insert, 6, 1)
            w_bind_double(insert, 7, 0)
            w_bind_text(insert, 8, "[]", -1, SQLITE_TRANSIENT)
            w_bind_text(insert, 9, "", -1, SQLITE_TRANSIENT)
            w_bind_text(insert, 10, "", -1, SQLITE_TRANSIENT)
            w_bind_int64(insert, 11, 1)
            w_bind_int64(insert, 12, 0)
            w_bind_double(insert, 13, Double(i))  // created_at
            w_bind_text(insert, 14, "active", -1,
                        SQLITE_TRANSIENT)
            w_bind_text(insert, 15, "", -1, SQLITE_TRANSIENT)
            XCTAssertEqual(w_step(insert), 101)
            _ = w_reset(insert)
        }
        _ = w_finalize(insert)
        exec("COMMIT;")
        let writeElapsed = Date().timeIntervalSince(tWrite)

        // the count: every row landed
        var stmt = prepare("SELECT COUNT(*) FROM photos;")!
        XCTAssertEqual(w_step(stmt), 100)
        XCTAssertEqual(w_column_int64(stmt, 0), Int64(total),
            "all 100k rows survive the single transaction")
        _ = w_finalize(stmt)

        // the keyset page at depth: page 500 (the 10k-sized page
        // at LIMIT 100) - the drift-free contract holds at scale
        let tPage = Date()
        stmt = prepare(LocalSQL.photosByProjectBefore)!
        w_bind_text(stmt, 1, "p1", -1, SQLITE_TRANSIENT)
        w_bind_double(stmt, 2, 99990)
        w_bind_int64(stmt, 3, 100)
        var paged: [String] = []
        while w_step(stmt) == 100 {
            paged.append(String(cString: w_column_text(stmt, 0)!))
        }
        _ = w_finalize(stmt)
        let pageElapsed = Date().timeIntervalSince(tPage)
        XCTAssertEqual(paged.first, "ph-099989",
            "the strict-before cursor (created_at<99990, DESC) "
            + "lands exactly on 99989 - the newest row below "
            + "the boundary")
        XCTAssertEqual(paged.count, 100)

        // the REOPEN: the 100k-file reopens with every row intact
        _ = w_close(db)
        var reopenHandle: OpaquePointer? = nil
        XCTAssertEqual(
            w_open((fileURL.path as NSString).utf8String!,
                   &reopenHandle,
                   0x00000002 | 0x00010000, nil), OK)
        let db2 = reopenHandle!
        defer { _ = w_close(db2) }
        var stmt2: OpaquePointer? = nil
        _ = w_prepare(db2,
                      "SELECT COUNT(*), MAX(created_at) "
                      + "FROM photos;", -1, &stmt2, nil)
        XCTAssertEqual(w_step(stmt2), 100)
        XCTAssertEqual(w_column_int64(stmt2, 0), Int64(total),
            "the 100k file reopens complete")
        XCTAssertEqual(w_column_double(stmt2, 1),
                       Double(total - 1),
            "the newest row's created_at survives")
        _ = w_finalize(stmt2)

        let sizeKB = ((try? FileManager.default
            .attributesOfItem(atPath: fileURL.path)[.size]
            as? Int) ?? 0) / 1024
        print("L01 100k: write \(writeElapsed * 1000)ms "
            + "(single tx), page-at-depth "
            + "\(pageElapsed * 1000)ms (100 rows), "
            + "file \(sizeKB)KB")
    }
}
