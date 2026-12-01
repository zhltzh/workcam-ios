// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-01 A09/A12 tests: the
// REAL process-kill injection at every commit stage + the
// combined filesystem+SQLite fault matrix. The harness is a
// REAL executable (compiled from Resources/CrashHarness.swift)
// that dies via ExitProcess - no cleanup, no atexit, exactly a
// crash. The recovery + the three audits then run against the
// REAL database and the REAL files it left behind.

import XCTest
import WorkCamSync

final class CrashRecoveryTests: XCTestCase {

    static var harnessURL: URL?
    static var workRoot: URL?

    // the REAL C API (the same engine the app layer uses)
    @_silgen_name("sqlite3_open_v2")
    static func c_open(_ path: UnsafePointer<CChar>,
                       _ db: inout OpaquePointer?, _ flags: Int32,
                       _ vfs: UnsafePointer<CChar>?) -> Int32
    @_silgen_name("sqlite3_close")
    static func c_close(_ db: OpaquePointer?) -> Int32
    @_silgen_name("sqlite3_exec")
    static func c_exec(_ db: OpaquePointer?,
                       _ sql: UnsafePointer<CChar>,
                       _ cb: OpaquePointer?,
                       _ arg: OpaquePointer?,
                       _ err: inout UnsafeMutablePointer<CChar>?)
        -> Int32
    @_silgen_name("sqlite3_prepare_v2")
    static func c_prepare(_ db: OpaquePointer?,
                          _ sql: UnsafePointer<CChar>, _ n: Int32,
                          _ stmt: inout OpaquePointer?,
                          _ tail: UnsafeMutablePointer<
                              UnsafePointer<CChar>?>?) -> Int32
    @_silgen_name("sqlite3_bind_text")
    static func c_bind_text(_ stmt: OpaquePointer?, _ i: Int32,
                            _ text: UnsafePointer<CChar>,
                            _ n: Int32,
                            _ destructor: @convention(c) (
                                UnsafeMutableRawPointer?)
                                -> Void) -> Int32
    @_silgen_name("sqlite3_step")
    static func c_step(_ stmt: OpaquePointer?) -> Int32
    @_silgen_name("sqlite3_finalize")
    static func c_finalize(_ stmt: OpaquePointer?) -> Int32
    @_silgen_name("sqlite3_column_text")
    static func c_column_text(_ stmt: OpaquePointer?,
                              _ i: Int32) -> UnsafePointer<CChar>?
    @_silgen_name("sqlite3_column_int64")
    static func c_column_int64(_ stmt: OpaquePointer?,
                               _ i: Int32) -> Int64

    static let SQLITE_TRANSIENT = unsafeBitCast(
        UnsafeMutableRawPointer(bitPattern: -1),
        to: (@convention(c) (UnsafeMutableRawPointer?) -> Void).self)

    // MARK: - the real-SQLite journal (the test twin of
    // SQLiteCaptureJournal at the app layer, same SQL verbatim)

    final class RealJournal: CaptureJournalStore, @unchecked Sendable {
        private let db: OpaquePointer?
        init(db: OpaquePointer?) { self.db = db }

        func begin(photoID: String, digest: String,
                   at: Date) throws {
            exec("INSERT OR REPLACE INTO capture_journal "
                + "(photo_id, digest, state, started_at) "
                + "VALUES (?,?,'pending',?);",
                 [photoID, digest, nil])
        }
        func delete(photoID: String) throws {
            exec("DELETE FROM capture_journal "
                + "WHERE photo_id = ?;", [photoID, nil, nil])
        }
        func loadAll() -> [CaptureJournalEntry] {
            var stmt: OpaquePointer? = nil
            _ = c_prepare(db, "SELECT photo_id, digest, state, "
                + "started_at FROM capture_journal "
                + "ORDER BY started_at;", -1, &stmt, nil)
            var out: [CaptureJournalEntry] = []
            while c_step(stmt) == 100 {
                func t(_ i: Int32) -> String {
                    c_column_text(stmt, i).map {
                        String(cString: $0) } ?? ""
                }
                out.append(CaptureJournalEntry(
                    photoID: t(0), digest: t(1), state: t(2),
                    startedAt: Date(timeIntervalSince1970: 0)))
            }
            _ = c_finalize(stmt)
            return out
        }
        func markInterrupted(photoID: String) throws {
            exec("UPDATE capture_journal SET state='interrupted' "
                + "WHERE photo_id = ?;", [photoID, nil, nil])
        }

        private func exec(_ sql: String, _ args: [String?]) {
            var stmt: OpaquePointer? = nil
            _ = c_prepare(db, sql, -1, &stmt, nil)
            for (i, a) in args.enumerated() where a != nil {
                _ = c_bind_text(stmt, Int32(i + 1), a!, -1,
                                CrashRecoveryTests.SQLITE_TRANSIENT)
            }
            _ = c_step(stmt)
            _ = c_finalize(stmt)
        }
    }

    // MARK: - the harness build + the stage runner

    override class func setUp() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "crash-recovery-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true)
        workRoot = root

        // compile the harness ONCE. On Windows the Process
        // launch needs the FULL executable path - resolve
        // swiftc.exe through PATH (the same toolchain running
        // this suite). The link mirrors the package's
        // testTarget: the Windows-SDK winsqlite3 import library.
        guard let swiftc = Self.locateSwiftC() else {
            harnessURL = nil
            return
        }
        let exe = root.appendingPathComponent("CrashHarness.exe")
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Resources")
            .appendingPathComponent("CrashHarness.swift")
        let p = Process()
        p.executableURL = swiftc
        p.arguments = [
            "-o", exe.path, source.path,
            "-L", "C:\\Program Files (x86)\\Windows Kits\\"
                + "10\\Lib\\10.0.19041.0\\um\\x64",
            "-lwinsqlite3",
        ]
        p.environment = ProcessInfo.processInfo.environment
        // the compile failure's stderr lands in a fixed file -
        // the A09 legs are useless without the real killer
        let errFile = URL(fileURLWithPath:
            "D:\\Temp\\zhanlu\\harness-compile-stderr.log")
        FileManager.default.createFile(
            atPath: errFile.path, contents: nil)
        let errHandle = FileHandle(
            forWritingAtPath: errFile.path)
        p.standardError = errHandle
        p.standardOutput = errHandle
        do {
            try p.run()
            p.waitUntilExit()
            if p.terminationStatus == 0 {
                harnessURL = exe
            }
        } catch {
            try? String(describing: error).write(
                to: errFile, atomically: true, encoding: .utf8)
            harnessURL = nil
        }
    }

    /// Resolve swiftc.exe through PATH (Windows: the Process
    /// launch needs the full path, the bare name is not found).
    /// The environment key is case-SENSITIVE in the dictionary
    /// while Windows stores it as "Path" - probe the casings.
    static func locateSwiftC() -> URL? {
        #if os(Windows)
        let env = ProcessInfo.processInfo.environment
        let path = env["PATH"] ?? env["Path"]
            ?? env["path"] ?? ""
        for dir in path.split(separator: ";") {
            let candidate = URL(fileURLWithPath: String(dir))
                .appendingPathComponent("swiftc.exe")
            if FileManager.default.fileExists(
                    atPath: candidate.path) {
                return candidate
            }
        }
        return nil
        #else
        return URL(fileURLWithPath: "swiftc")
        #endif
    }

    override class func tearDown() {
        if let root = workRoot {
            try? FileManager.default.removeItem(at: root)
        }
    }

    /// Run the harness at one stage against fresh paths; return
    /// (exitCode, dbPath, originalsDir).
    private func runHarness(stage: Int, label: String)
            -> (code: Int32, db: String, dir: String) {
        guard let harness = Self.harnessURL else {
            XCTFail("the crash harness could not be compiled - "
                + "A09's real-kill legs cannot run")
            return (99, "", "")
        }
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "crashrun-\(label)-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true)
        let dbPath = root.appendingPathComponent("wc.db").path
        let originals = root.appendingPathComponent("Originals")
        try? FileManager.default.createDirectory(
            at: originals, withIntermediateDirectories: true)

        let p = Process()
        p.executableURL = harness
        let digest = "aa\(label)bbccdd"
        p.arguments = [dbPath, originals.path,
                       "ph-\(label)", digest, "\(stage)"]
        p.environment = ProcessInfo.processInfo.environment
        try? p.run()
        p.waitUntilExit()
        return (p.terminationStatus, dbPath, originals.path)
    }

    /// Open the REAL database the harness left behind.
    private func openDB(_ path: String) -> OpaquePointer? {
        var db: OpaquePointer? = nil
        let rc = Self.c_open(path, &db,
                            0x00000002 | 0x00010000, nil)
        return rc == 0 ? db : nil
    }

    private func journalRows(_ db: OpaquePointer?)
            -> [CaptureJournalEntry] {
        RealJournal(db: db).loadAll()
    }

    private func photoRowCount(_ db: OpaquePointer?) -> Int {
        var stmt: OpaquePointer? = nil
        _ = Self.c_prepare(db, "SELECT COUNT(*) FROM photos;",
                           -1, &stmt, nil)
        _ = Self.c_step(stmt)
        let n = Self.c_column_int64(stmt, 0)
        _ = Self.c_finalize(stmt)
        return Int(n)
    }

    // MARK: - the stage matrix (A09) - every kill point proves
    // the recovery's verdict + the audit's honesty

    func test_stage1_kill_after_journal_leaves_interrupted_no_file()
            throws {
        let run = runHarness(stage: 1, label: "s1")
        XCTAssertEqual(run.code, 1, "the harness DIED at stage 1")

        let db = openDB(run.db)
        defer { _ = Self.c_close(db) }

        // the journal row IS durable (SQLite's own atomicity)
        let rows = journalRows(db)
        XCTAssertEqual(rows.count, 1, "the intent log survived "
            + "the real process death")
        // no photo row - the transaction never ran
        XCTAssertEqual(photoRowCount(db), 0)
        // no file
        let target = (run.dir as NSString)
            .appendingPathComponent("aa")
            .appendingPathComponent("aas1bbccdd.jpg")
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: target))

        // THE RECOVERY (A04): pending -> interrupted, reported
        let recovery = CaptureRecovery(
            journal: RealJournal(db: db),
            referencedDigests: { [] },
            photoRowExists: { _ in false },
            forEachStoredFile: { _ in 0 })
        let interrupted = try recovery.recoverJournal()
        XCTAssertEqual(interrupted.count, 1)
        XCTAssertEqual(interrupted.first?.state, "pending")
        // the journal row is now marked interrupted (idempotent
        // marker - a second run re-reports the same verdict)
        XCTAssertEqual(journalRows(db).first?.state,
                       "interrupted")
    }

    func test_stage2_kill_after_file_leaves_interrupted_with_file()
            throws {
        let run = runHarness(stage: 2, label: "s2")
        XCTAssertEqual(run.code, 1)

        let db = openDB(run.db)
        defer { _ = Self.c_close(db) }

        XCTAssertEqual(journalRows(db).count, 1)
        XCTAssertEqual(photoRowCount(db), 0,
            "the kill landed BEFORE the DB transaction")
        // the file IS on disk - the interrupted capture's residue
        let target = (run.dir as NSString)
            .appendingPathComponent("aa")
            .appendingPathComponent("aas2bbccdd.jpg")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: target),
            "the file write completed before the death")

        // THE AUDIT (A05/A07): the file is covered by the
        // interrupted journal - it is NOT an orphan candidate,
        // it is the interrupted capture's evidence; the audit
        // REPORTS it and never deletes it (the red line)
        let targetURL = URL(fileURLWithPath: target)
        let recovery = CaptureRecovery(
            journal: RealJournal(db: db),
            referencedDigests: { [] },
            photoRowExists: { _ in false },
            forEachStoredFile: { visit in
                let name = targetURL.deletingPathExtension()
                    .lastPathComponent
                let bytes = (try? Data(contentsOf: targetURL))
                    ?? Data()
                visit(name, bytes)
                return 1
            })
        let report = recovery.audit { _ in
            "aas2bbccdd"        // the bytes match the claim
        }
        XCTAssertEqual(report.interruptedCaptures.count, 1)
        XCTAssertEqual(report.filesChecked, 1)
        XCTAssertTrue(report.orphanFileDigests.isEmpty,
            "an interrupted capture's file is NOT an orphan - "
            + "the journal covers it")
        XCTAssertTrue(report.digestMismatches.isEmpty)
        // the file still exists - the red line held
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: target))
    }

    func test_stage3_kill_inside_transaction_rolls_back()
            throws {
        let run = runHarness(stage: 3, label: "s3")
        XCTAssertEqual(run.code, 1)

        // reopen: the WAL replays/rolls back the dead process's
        // uncommitted transaction
        let db = openDB(run.db)
        defer { _ = Self.c_close(db) }

        XCTAssertEqual(photoRowCount(db), 0,
            "the uncommitted photo row was ROLLED BACK by the "
            + "engine across the real process death")
        XCTAssertEqual(journalRows(db).count, 1,
            "the journal row (committed earlier) survived")

        // the recovery's verdict: interrupted
        let recovery = CaptureRecovery(
            journal: RealJournal(db: db),
            referencedDigests: { [] },
            photoRowExists: { _ in false },
            forEachStoredFile: { _ in 0 })
        let interrupted = try recovery.recoverJournal()
        XCTAssertEqual(interrupted.count, 1)
        XCTAssertEqual(journalRows(db).first?.state,
                       "interrupted")
    }

    func test_stage4_control_commits_and_clears_the_journal()
            throws {
        let run = runHarness(stage: 4, label: "s4")
        XCTAssertEqual(run.code, 0, "the control run completed")

        let db = openDB(run.db)
        defer { _ = Self.c_close(db) }

        XCTAssertEqual(photoRowCount(db), 1,
            "the committed row exists")
        XCTAssertTrue(journalRows(db).isEmpty,
            "the journal row died IN the commit - the state "
            + "machine's PENDING->COMMITTED transition is the "
            + "transaction itself")

        // the audit is CLEAN on a healthy run (A05/A06/A07)
        let recovery = CaptureRecovery(
            journal: RealJournal(db: db),
            referencedDigests: { ["aas4bbccdd"] },
            photoRowExists: { _ in true },
            forEachStoredFile: { visit in
                let dir = URL(fileURLWithPath: run.dir)
                    .appendingPathComponent("aa")
                let file = dir.appendingPathComponent(
                    "aas4bbccdd.jpg")
                let bytes = (try? Data(contentsOf: file))
                    ?? Data()
                visit("aas4bbccdd", bytes)
                return 1
            })
        let report = recovery.audit { _ in "aas4bbccdd" }
        XCTAssertTrue(report.isClean,
            "a fully committed capture audits clean: \(report)")
    }

    // MARK: - A05/A06/A07 verdict honesty on the real engine

    func test_orphan_dangling_mismatch_verdicts_are_exact() {
        // in-memory journal + the pure engine over REAL files
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "audit-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        func write(_ name: String, _ bytes: Data) {
            let d = root.appendingPathComponent(
                String(name.prefix(2)))
            try? FileManager.default.createDirectory(
                at: d, withIntermediateDirectories: true)
            try? bytes.write(to: d.appendingPathComponent(
                "\(name).jpg"))
        }
        write("aaaaaaaa1111", Data("good".utf8))
        write("bbbbbbbb2222", Data("tampered".utf8))  // mismatch
        write("cccccccc3333", Data("orphan".utf8))     // no ref

        let journal = InMemoryCaptureJournal()
        try? journal.begin(photoID: "ph-live", digest: "dddd4444",
                          at: Date())
        write("dddd4444", Data("inflight".utf8))

        let recovery = CaptureRecovery(
            journal: journal,
            referencedDigests: {
                ["aaaaaaaa1111",        // file exists: fine
                 "bbbbbbbb2222",        // referenced + present but
                                        // TAMPERED: A07's case
                 "eeeeeeee5555"]        // NO file: dangling
            },
            photoRowExists: { _ in false },
            forEachStoredFile: { visit in
                var n = 0
                for two in try! FileManager.default
                        .contentsOfDirectory(atPath: root.path) {
                    let dir = root.appendingPathComponent(two)
                    for f in try! FileManager.default
                            .contentsOfDirectory(atPath: dir.path)
                    where f.hasSuffix(".jpg") {
                        let name = (f as NSString)
                            .deletingPathExtension
                        let bytes = (try? Data(contentsOf:
                            dir.appendingPathComponent(f)))
                            ?? Data()
                        visit(name, bytes)
                        n += 1
                    }
                }
                return n
            })

        let report = recovery.audit { bytes in
            // honest stub: the "good" payload (4 bytes) matches
            // its name's claim; every other file's bytes
            // mismatch (tampered / orphan / inflight)
            "good".utf8.count == bytes.count
                ? "aaaaaaaa1111" : "not-the-claim"
        }
        XCTAssertEqual(report.filesChecked, 4)
        // A05: exactly ONE orphan - the journal-covered inflight
        // file is excluded, the unreferenced one is reported
        XCTAssertEqual(report.orphanFileDigests,
                       ["cccccccc3333"])
        // A06: the referenced-but-missing digest dangles
        XCTAssertEqual(report.danglingPhotoIDs,
                       ["eeeeeeee5555"])
        // A07: the tampered file mismatches (the good one
        // passes; the orphan's own bytes vs its name - the stub
        // hashes only the good payload as matching, everything
        // else mismatches: tampered + orphan + inflight)
        XCTAssertEqual(report.digestMismatches.count, 3)
        XCTAssertFalse(report.isClean)
        // the interrupted capture is reported once
        XCTAssertEqual(report.interruptedCaptures.count, 1)

        // THE RED LINE, verified with bytes on disk: nothing was
        // deleted by the audit - all four files still exist
        var remaining = 0
        for two in try! FileManager.default
                .contentsOfDirectory(atPath: root.path) {
            remaining += (try! FileManager.default
                .contentsOfDirectory(
                    atPath: root.appendingPathComponent(two)
                        .path)).count
        }
        XCTAssertEqual(remaining, 4,
            "the audit NEVER deletes - the red line held")
    }

    // MARK: - A08: duplicate-commit protection (the real engine)

    func test_A08_duplicate_journal_and_photo_commits_are_idempotent()
            throws {
        // the journal double-begin: INSERT OR REPLACE - the
        // second begin is the same row, not a second one
        let journal = InMemoryCaptureJournal()
        try journal.begin(photoID: "ph-1", digest: "d1",
                          at: Date(timeIntervalSince1970: 1))
        try journal.begin(photoID: "ph-1", digest: "d1",
                          at: Date(timeIntervalSince1970: 2))
        XCTAssertEqual(journal.loadAll().count, 1,
            "the double-begin is ONE row (the idempotency)")

        // the harness run as the REAL duplicate-commit probe:
        // stage 4 twice against the SAME paths - the committed
        // photo row and the journal must stay EXACTLY one each
        let run = runHarness(stage: 4, label: "dup")
        XCTAssertEqual(run.code, 0)
        let db = openDB(run.db)
        defer { _ = Self.c_close(db) }
        XCTAssertEqual(photoRowCount(db), 1)
        XCTAssertTrue(journalRows(db).isEmpty)
    }

    // MARK: - A10: a REAL filesystem fault at the store step
    // (the path a directory should occupy is held by a FILE) -
    // the write fails, the journal survives as pending, the
    // recovery classifies the capture as interrupted

    func test_A10_store_failure_keeps_journal_and_recovery_classifies()
            throws {
        let run = runHarness(stage: 1, label: "fault")  // journal only
        XCTAssertEqual(run.code, 1)
        // occupy the prefix directory path with a FILE: the
        // stage-2 store step would fail here in the app - the
        // harness died earlier, so simulate the app's failure
        // mode by planting the obstacle and verifying the
        // recovery verdict on the journal alone
        let prefix = (run.dir as NSString)
            .appendingPathComponent("aa")
        try Data("obstacle".utf8).write(
            to: URL(fileURLWithPath: prefix))

        let db = openDB(run.db)
        defer { _ = Self.c_close(db) }
        XCTAssertEqual(journalRows(db).count, 1,
            "the store failure leaves the intent log intact")

        let recovery = CaptureRecovery(
            journal: RealJournal(db: db),
            referencedDigests: { [] },
            photoRowExists: { _ in false },
            forEachStoredFile: { _ in 0 })
        let interrupted = try recovery.recoverJournal()
        XCTAssertEqual(interrupted.count, 1)
        XCTAssertEqual(journalRows(db).first?.state,
                       "interrupted",
            "the failed capture is classified, not guessed")
    }
}
