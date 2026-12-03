// FM-03 E19: hostile input, path safety, and data isolation over
// the REAL engine. Three legs:
//  1. ZIP entry-name policy - both writers refuse Zip Slip
//  2. SQL-injection strings as DATA round-trip verbatim (bound
//     parameters never execute)
//  3. project isolation - one project's photo list can never leak
//     another project's rows (real file, real FK, real query)

import XCTest
import Foundation
import WorkCamSync
@testable import WorkCamEvidence

final class HostileInputTests: XCTestCase {

    // ---- 1. the Zip Slip gate ----

    func test_zipwriter_refuses_hostile_names() throws {
        var zip = ZipWriter()
        let hostile: [(String, String)] = [
            ("../evil.txt", "parent traversal"),
            ("../../evil.txt", "parent traversal"),
            ("photos/../../evil.txt", "parent traversal"),
            ("..\\evil.txt", "parent traversal"),
            ("/etc/passwd", "absolute path"),
            ("\\Windows\\evil.dll", "absolute path"),
            ("C:\\evil.dll", "drive letter"),
            ("c:data.txt", "drive letter"),
            ("folder/D:x.txt", "drive letter"),
            ("", "empty name"),
        ]
        for (name, _) in hostile {
            XCTAssertThrowsError(try zip.addEntry(
                name: name, data: Data([1, 2, 3])),
                "ZipWriter accepted hostile name: <\(name)>")
        }
        // the refusals left the writer USABLE and clean
        try zip.addEntry(name: "photos/photo-1.jpg", data: Data([9]))
        let bytes = try zip.finalize()
        XCTAssertTrue(bytes.count > 0)
    }

    func test_streaming_refuses_hostile_names() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wcam-hostile-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: url) }
        let zip = try StreamingZipArchive(fileURL: url)
        for name in ["../evil.txt", "/etc/passwd",
                     "C:\\evil.dll", "a/../../x", ""] {
            XCTAssertThrowsError(
                try zip.addEntry(name: name, data: Data([1])),
                "StreamingZipArchive accepted hostile name: <\(name)>")
        }
        // a refused name does NOT poison the duplicate set - the
        // same name is refusable again (and a legal name flows)
        XCTAssertThrowsError(
            try zip.addEntry(name: "../evil.txt", data: Data([1])))
        try zip.addEntry(name: "manifest.json", data: Data(#"{"a":1}"#.utf8))
        try zip.finalize()
    }

    func test_legal_names_still_flow() throws {
        // the narrow gate: normal engineering names untouched
        var zip = ZipWriter()
        try zip.addEntry(name: "photos/photo-1.jpg", data: Data([1]))
        try zip.addEntry(name: "evidence/manifest.json", data: Data([2]))
        try zip.addEntry(name: "照片-7.jpg", data: Data([3]))  // UTF-8
        try zip.addEntry(name: "site plan.rev2.pdf", data: Data([4]))
        try zip.addEntry(name: "a b c.txt", data: Data([5]))
        _ = try zip.finalize()      // throws if anything is off
    }

    // ---- 2. SQL-injection strings as DATA (real engine) ----

    func test_injection_strings_round_trip_verbatim() {
        let db = UnsafeDBHelper.make()
        defer { UnsafeDBHelper.dispose(db) }
        UnsafeDBHelper.migrate(db)
        let payload = [
            "'; DROP TABLE photos; --",
            "x' OR '1'='1",
            "1; DELETE FROM projects WHERE 1=1; --",
            "\u{201E}; UPDATE photos SET state='gone'",
        ]
        for (i, evil) in payload.enumerated() {
            let ok = UnsafeDBHelper.exec(db, """
                INSERT INTO projects (project_id, name, description,
                    site_address, status, revision, created_at,
                    updated_at)
                VALUES ('p-\(i)', ?, '', '', 'active', 1,
                    1000.0, 1000.0);
                """, bind: [evil])
            XCTAssertTrue(ok, "insert \(i) failed")
        }
        // the table still exists and every row reads back VERBATIM
        let rows = UnsafeDBHelper.query(db,
            "SELECT name FROM projects ORDER BY project_id;")
        XCTAssertEqual(rows.count, payload.count)
        for (i, evil) in payload.enumerated() {
            XCTAssertEqual(rows[i], evil,
                "row \(i) did not round-trip verbatim")
        }
        let tables = UnsafeDBHelper.query(db,
            "SELECT name FROM sqlite_master WHERE type='table' AND name='projects';")
        XCTAssertEqual(tables.count, 1,
            "the projects table was destroyed by data")
    }

    // ---- 3. project isolation (real engine) ----

    func test_project_photo_isolation_on_real_file() {
        let db = UnsafeDBHelper.make()
        defer { UnsafeDBHelper.dispose(db) }
        UnsafeDBHelper.migrate(db)
        UnsafeDBHelper.exec(db, """
            INSERT INTO projects (project_id, name, description,
                site_address, status, revision, created_at,
                updated_at)
            VALUES ('p-a', 'A', '', '', 'active', 1, 1.0, 1.0),
                   ('p-b', 'B', '', '', 'active', 1, 1.0, 1.0);
            """)
        func photo(_ id: String, _ project: String) -> String {
            """
            INSERT INTO photos (photo_id, project_id,
                original_sha256, original_filename, mime_type,
                byte_size, captured_at, has_original_on_disk,
                is_bound, state, tags, category, note,
                location_display, created_at)
            VALUES ('\(id)', '\(project)',
                '\(String(repeating: "a", count: 64))',
                'f.jpg', 'image/jpeg', 10, 5.0, 1, 0, 'active',
                '[]', '', '', '', 5.0);
            """
        }
        UnsafeDBHelper.exec(db, photo("ph-1", "p-a"))
        UnsafeDBHelper.exec(db, photo("ph-2", "p-a"))
        UnsafeDBHelper.exec(db, photo("ph-3", "p-b"))
        // p-a's list NEVER contains p-b's photo - and the FK makes
        // cross-project fabrication structurally impossible anyway
        let a = UnsafeDBHelper.query(db, """
            SELECT photo_id FROM photos WHERE project_id='p-a'
            ORDER BY photo_id;
            """)
        XCTAssertEqual(a, ["ph-1", "ph-2"])
        let b = UnsafeDBHelper.query(db, """
            SELECT photo_id FROM photos WHERE project_id='p-b';
            """)
        XCTAssertEqual(b, ["ph-3"])
        // a FK violation (photo for a missing project) refuses
        let fkOk = UnsafeDBHelper.exec(db, photo("ph-4", "p-ghost"))
        XCTAssertFalse(fkOk, "the FK let a ghost-project photo in")
    }
}

/// The real-engine helper for THIS file (the w_* surface is
/// internal to the test target; this wraps it so each test gets a
/// clean real file without re-declaring the C symbols).
enum UnsafeDBHelper {

    static func make() -> OpaquePointer? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wcam-hostile-\(UUID().uuidString).db")
        lastURL = url
        var handle: OpaquePointer? = nil
        _ = w_open((url.path as NSString).utf8String!, &handle,
                   0x00000002 | 0x00000004 | 0x00010000, nil)
        _ = w_exec(handle, "PRAGMA foreign_keys=ON;", nil, nil, nil)
        return handle
    }

    private static var lastURL: URL?

    static func dispose(_ db: OpaquePointer?) {
        _ = w_close(db)
        if let url = lastURL {
            try? FileManager.default.removeItem(at: url)
            lastURL = nil
        }
    }

    static func migrate(_ db: OpaquePointer?) {
        for sql in WorkCamSync.LocalSchema.migrations {
            _ = w_exec(db, (sql as NSString).utf8String!,
                       nil, nil, nil)
        }
    }

    @discardableResult
    static func exec(_ db: OpaquePointer?, _ sql: String,
                     bind: [String] = []) -> Bool {
        var stmt: OpaquePointer? = nil
        guard w_prepare(db, (sql as NSString).utf8String!, -1,
                        &stmt, nil) == OK else { return false }
        defer { _ = w_finalize(stmt) }
        for (i, text) in bind.enumerated() {
            _ = w_bind_text(stmt, Int32(i + 1),
                            (text as NSString).utf8String!,
                            Int32(text.utf8.count), SQLITE_TRANSIENT)
        }
        return w_step(stmt) == DONE
    }

    static func query(_ db: OpaquePointer?, _ sql: String)
            -> [String] {
        var stmt: OpaquePointer? = nil
        guard w_prepare(db, (sql as NSString).utf8String!, -1,
                        &stmt, nil) == OK else { return [] }
        defer { _ = w_finalize(stmt) }
        var rows: [String] = []
        while w_step(stmt) == ROW {
            if let c = w_column_text(stmt, 0) {
                rows.append(String(cString: c))
            }
        }
        return rows
    }
}
