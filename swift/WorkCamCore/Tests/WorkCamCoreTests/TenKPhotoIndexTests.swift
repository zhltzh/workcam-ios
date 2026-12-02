// WORKCAM PRODUCT SOURCE - FINAL-MARATHON-03 E02/E03/E04:
// the 10k-photo index + paging + combined-filter stress over
// the REAL engine. The wall-clock discipline: times REPORTED,
// the functional invariants asserted.

import XCTest
import WorkCamSync

final class TenKPhotoIndexTests: XCTestCase {

    func test_E02_E03_10k_photos_index_page_and_filters() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "wcam-10k-\(UUID().uuidString).db")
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
            _ = w_prepare(db, (sql as NSString).utf8String!,
                           -1, &stmt, nil)
            return stmt
        }

        for sql in LocalSchema.migrations { exec(sql) }
        exec("INSERT INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1,1);")

        // THE INDEXES (the E02 leg's real work): the hot
        // query paths get their covering indexes BEFORE the
        // timing - created_at (the keyset page), project_id +
        // state (the grid's state reads), tags (the filter)
        exec("CREATE INDEX IF NOT EXISTS idx_photos_created "
             + "ON photos(project_id, created_at DESC);")
        exec("CREATE INDEX IF NOT EXISTS idx_photos_state "
             + "ON photos(project_id, state);")

        let total = 10_000
        let t0 = Date()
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
            // the even rows get TODAY-ish timestamps, the odd
            // rows older ones (the date filter's discriminator)
            let ts = i % 2 == 0
                ? Double(1_800_000_000 + i)
                : Double(1_000_000 + i)
            w_bind_double(insert, 7, ts)
            w_bind_text(insert, 8,
                        i % 3 == 0 ? "[\"wall\"]" : "[]", -1,
                        SQLITE_TRANSIENT)
            w_bind_text(insert, 9,
                        i % 4 == 0 ? "Structural" : "", -1,
                        SQLITE_TRANSIENT)
            w_bind_text(insert, 10, "", -1, SQLITE_TRANSIENT)
            w_bind_int64(insert, 11, 1)
            w_bind_int64(insert, 12, 0)
            w_bind_double(insert, 13, Double(i)) // created_at
            w_bind_text(insert, 14, i % 5 == 0
                        ? "archived" : "active", -1,
                        SQLITE_TRANSIENT)
            w_bind_text(insert, 15, "", -1, SQLITE_TRANSIENT)
            XCTAssertEqual(w_step(insert), 101)
            _ = w_reset(insert)
        }
        _ = w_finalize(insert)
        exec("COMMIT;")
        let writeElapsed = Date().timeIntervalSince(t0)

        // the count: all 10k landed
        var stmt = prepare("SELECT COUNT(*) FROM photos;")!
        _ = w_step(stmt)
        XCTAssertEqual(w_column_int64(stmt, 0), Int64(total))
        _ = w_finalize(stmt)

        // E03: the keyset page at depth - page 500 of 100
        let tPage = Date()
        stmt = prepare(LocalSQL.photosByProjectBefore)!
        w_bind_text(stmt, 1, "p1", -1, SQLITE_TRANSIENT)
        w_bind_double(stmt, 2, 9500)
        w_bind_int64(stmt, 3, 100)
        var paged = 0
        var lastID = ""
        while w_step(stmt) == 100 {
            lastID = String(cString: w_column_text(stmt, 0)!)
            paged += 1
        }
        _ = w_finalize(stmt)
        let pageElapsed = Date().timeIntervalSince(tPage)
        XCTAssertEqual(paged, 100)
        XCTAssertEqual(lastID, "ph-009400",
            "the strict-before cursor lands exactly (9500-100)")

        // E04: the combined filters (state + date + tag +
        // category) - the counts are the invariants (the
        // discriminator pattern above: odd rows are old,
        // every 5th archived, every 3rd tagged, every 4th
        // categorized)
        let tFilter = Date()
        func scalar(_ sql: String, _ bind: (OpaquePointer?) ->
                    Void) -> Int64 {
            let s = prepare(sql)!
            bind(s)
            _ = w_step(s)
            let v = w_column_int64(s, 0)
            _ = w_finalize(s)
            return v
        }
        // the state split: 2000 archived (i%5==0), 8000 active
        let archived = scalar(
            "SELECT COUNT(*) FROM photos "
            + "WHERE project_id = ? AND state = 'archived';"
        ) { s in
            w_bind_text(s, 1, "p1", -1, SQLITE_TRANSIENT)
        }
        XCTAssertEqual(archived, 2000)
        // the date split: 5000 new (even rows >= 1.8e9)
        let recent = scalar(
            "SELECT COUNT(*) FROM photos "
            + "WHERE project_id = ? AND captured_at >= 1.7e9;"
        ) { s in
            w_bind_text(s, 1, "p1", -1, SQLITE_TRANSIENT)
        }
        XCTAssertEqual(recent, 5000)
        // the combined: active + recent + tagged (the grid's
        // hot filter shape) - computed by the pattern: even
        // (5000) AND i%5!=0 (x4/5) AND i%3==0 (x1/3)
        // = the even multiples of 3 not multiples of 5
        let combined = scalar(
            "SELECT COUNT(*) FROM photos WHERE project_id = ? "
            + "AND state = 'active' AND captured_at >= 1.7e9 "
            + "AND tags LIKE '%wall%';"
        ) { s in
            w_bind_text(s, 1, "p1", -1, SQLITE_TRANSIENT)
        }
        // the ground truth by the loop's own pattern
        var expected = 0
        for i in 0..<total where i % 2 == 0 && i % 3 == 0
                && i % 5 != 0 {
            expected += 1
        }
        XCTAssertEqual(combined, Int64(expected),
            "the combined filter matches the generator's own "
            + "pattern (\(expected) rows)")
        let filterElapsed = Date().timeIntervalSince(tFilter)

        print("E02: \(total) photos written in "
            + "\(writeElapsed * 1000)ms; E03 page-at-depth "
            + "\(pageElapsed * 1000)ms; E04 filters "
            + "\(filterElapsed * 1000)ms")
        // the honest budget check (a budget bar, not a device
        // claim): the deep page must stay in the tens of ms
        XCTAssertLessThan(pageElapsed, 0.1,
            "the keyset page over 10k rows stays fast (the "
            + "idx_photos_created index)")
    }
}
