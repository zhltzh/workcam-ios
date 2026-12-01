// CrashHarness - BREAKTHROUGH-01 A09: the REAL process-kill
// injection. A standalone executable that reproduces the
// capture pipeline's stages against a REAL SQLite database and
// REAL files, then TERMINATES ITSELF at the requested stage via
// ExitProcess (an immediate death: no cleanup, no atexit, no
// SQLite close - exactly what a crash or a SIGKILL is).
//
// Usage: CrashHarness.exe <dbPath> <originalsDir> <photoID> <digest> <stage>
//   stage 1: die AFTER the journal insert (file not yet written)
//   stage 2: die AFTER the file store (before the DB transaction)
//   stage 3: die INSIDE the uncommitted DB transaction (the
//            BEGIN ran, the photo row was written, no COMMIT -
//            the WAL must roll it back on the next open)
//   stage 4: run the WHOLE pipeline to completion (the control)
//
// The SQL and the file layout mirror CaptureSavePipeline and
// LocalDatabase verbatim (the journal SQL matches the v7
// schema; the file is content-addressed under
// <originalsDir>/<digest-prefix-2>/<digest>.jpg).

import Foundation

@_silgen_name("sqlite3_open_v2")
func h_open(_ path: UnsafePointer<CChar>,
            _ db: inout OpaquePointer?, _ flags: Int32,
            _ vfs: UnsafePointer<CChar>?) -> Int32
@_silgen_name("sqlite3_exec")
func h_exec(_ db: OpaquePointer?, _ sql: UnsafePointer<CChar>,
            _ cb: OpaquePointer?, _ arg: OpaquePointer?,
            _ err: inout UnsafeMutablePointer<CChar>?) -> Int32
@_silgen_name("sqlite3_prepare_v2")
func h_prepare(_ db: OpaquePointer?, _ sql: UnsafePointer<CChar>,
               _ n: Int32, _ stmt: inout OpaquePointer?,
               _ tail: UnsafeMutablePointer<
                   UnsafePointer<CChar>?>?) -> Int32
@_silgen_name("sqlite3_bind_text")
func h_bind_text(_ stmt: OpaquePointer?, _ i: Int32,
                 _ text: UnsafePointer<CChar>, _ n: Int32,
                 _ destructor: @convention(c) (
                     UnsafeMutableRawPointer?) -> Void) -> Int32
@_silgen_name("sqlite3_bind_double")
func h_bind_double(_ stmt: OpaquePointer?, _ i: Int32,
                   _ v: Double) -> Int32
@_silgen_name("sqlite3_step")
func h_step(_ stmt: OpaquePointer?) -> Int32
@_silgen_name("sqlite3_finalize")
func h_finalize(_ stmt: OpaquePointer?) -> Int32
@_silgen_name("ExitProcess")
func ExitProcess(_ code: UInt32) -> Never

let SQLITE_TRANSIENT = unsafeBitCast(
    UnsafeMutableRawPointer(bitPattern: -1),
    to: (@convention(c) (UnsafeMutableRawPointer?) -> Void).self)

// ---- the arguments ----
var args = CommandLine.arguments
guard args.count == 6 else {
    FileHandle.standardError.write(
        "usage: harness <db> <originalsDir> <photoID> <digest> <stage>\n".data(using: .utf8)!)
    ExitProcess(2)
}
let dbPath = args[1]
let originalsDir = args[2]
let photoID = args[3]
let digest = args[4]
let stage = Int32(args[5]) ?? 0

// ---- open the REAL database (create; WAL like production) ----
var db: OpaquePointer? = nil
let rc = h_open(dbPath, &db,
                0x00000002 | 0x00000004 | 0x00010000, nil)
if rc != 0 { ExitProcess(3) }
var err: UnsafeMutablePointer<CChar>? = nil
_ = h_exec(db, "PRAGMA journal_mode=WAL;", nil, nil, &err)

func exec(_ sql: String) {
    _ = h_exec(db, sql, nil, nil, &err)
}

// the schema (the migrations ladder, verbatim enough for the
// tables this harness touches)
for sql in [
    "CREATE TABLE IF NOT EXISTS projects (project_id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', site_address TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'active', revision INTEGER NOT NULL DEFAULT 1, created_at REAL NOT NULL, updated_at REAL NOT NULL);",
    "CREATE TABLE IF NOT EXISTS photos (photo_id TEXT PRIMARY KEY, project_id TEXT NOT NULL REFERENCES projects(project_id), original_sha256 TEXT NOT NULL DEFAULT '', original_filename TEXT NOT NULL, mime_type TEXT NOT NULL, byte_size INTEGER NOT NULL, captured_at REAL, tags TEXT NOT NULL DEFAULT '[]', category TEXT NOT NULL DEFAULT '', note TEXT NOT NULL DEFAULT '', has_original_on_disk INTEGER NOT NULL DEFAULT 0, is_bound INTEGER NOT NULL DEFAULT 0, created_at REAL NOT NULL, state TEXT NOT NULL DEFAULT 'active' CHECK (state IN ('active','archived')), location_display TEXT NOT NULL DEFAULT '');",
    "CREATE TABLE IF NOT EXISTS capture_journal (photo_id TEXT PRIMARY KEY, digest TEXT NOT NULL, state TEXT NOT NULL DEFAULT 'pending' CHECK (state IN ('pending','interrupted')), started_at REAL NOT NULL);",
] {
    exec(sql)
}
exec("INSERT OR REPLACE INTO projects (project_id, name, created_at, updated_at) VALUES ('p1','P',1.0,1.0);")

func bindAndStep(_ sql: String, _ binders: (OpaquePointer?) -> Void) {
    var stmt: OpaquePointer? = nil
    _ = h_prepare(db, sql, -1, &stmt, nil)
    binders(stmt)
    _ = h_step(stmt)
    _ = h_finalize(stmt)
}

// ---- STAGE 1: the journal insert (its own auto-commit) ----
bindAndStep("""
INSERT OR REPLACE INTO capture_journal
(photo_id, digest, state, started_at)
VALUES (?,?,'pending',1.0);
""") { stmt in
    h_bind_text(stmt, 1, photoID, -1, SQLITE_TRANSIENT)
    h_bind_text(stmt, 2, digest, -1, SQLITE_TRANSIENT)
    h_bind_double(stmt, 3, 1.0)
}
if stage == 1 {
    ExitProcess(1)          // REAL death: journal durable, no file
}

// ---- STAGE 2: the content-addressed file store ----
let prefixDir = (originalsDir as NSString)
    .appendingPathComponent(String(digest.prefix(2)))
try? FileManager.default.createDirectory(
    atPath: prefixDir, withIntermediateDirectories: true)
let target = (prefixDir as NSString)
    .appendingPathComponent("\(digest).jpg")
let bytes = Data("harness-photo-bytes-\(digest)".utf8)
try? bytes.write(to: URL(fileURLWithPath: target))
if stage == 2 {
    ExitProcess(1)          // REAL death: file present, no row
}

// ---- STAGE 3: the capture transaction (BEGIN, row, NO COMMIT)
if stage == 3 {
    exec("BEGIN IMMEDIATE;")
    bindAndStep("""
    INSERT OR REPLACE INTO photos
    (photo_id, project_id, original_sha256, original_filename,
     mime_type, byte_size, created_at)
    VALUES (?, 'p1', ?, 'h.jpg', 'image/jpeg', ?, 1.0);
    """) { stmt in
        h_bind_text(stmt, 1, photoID, -1, SQLITE_TRANSIENT)
        h_bind_text(stmt, 2, digest, -1, SQLITE_TRANSIENT)
        h_bind_double(stmt, 3, Double(bytes.count))
    }
    ExitProcess(1)          // REAL death inside the open
                             // transaction - the WAL must roll
                             // this back on the next open
}

// ---- STAGE 4: the full pipeline (the control) ----
exec("BEGIN IMMEDIATE;")
bindAndStep("""
INSERT OR REPLACE INTO photos
(photo_id, project_id, original_sha256, original_filename,
 mime_type, byte_size, created_at)
VALUES (?, 'p1', ?, 'h.jpg', 'image/jpeg', ?, 1.0);
""") { stmt in
    h_bind_text(stmt, 1, photoID, -1, SQLITE_TRANSIENT)
    h_bind_text(stmt, 2, digest, -1, SQLITE_TRANSIENT)
    h_bind_double(stmt, 3, Double(bytes.count))
}
bindAndStep("DELETE FROM capture_journal WHERE photo_id = ?;")
    { stmt in
    h_bind_text(stmt, 1, photoID, -1, SQLITE_TRANSIENT)
}
exec("COMMIT;")
ExitProcess(0)
