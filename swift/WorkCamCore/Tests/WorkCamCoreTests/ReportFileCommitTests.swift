// WORKCAM PRODUCT SOURCE - J20 tests: the report file commit's
// four contracts on REAL Windows execution.

import XCTest
import WorkCamSync

final class ReportFileCommitTests: XCTestCase {

    /// A minimal valid PDF (the three markers).
    private let validPDF = Data(
        "%PDF-1.4\n1 0 obj\nendobj\nstartxref\n9\n%%EOF\n".utf8)

    private func makeDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "rfc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        return dir
    }

    // 1. the happy path: the verified bytes land at the final
    //    name and read back identical
    func test_atomic_commit_lands_verified_bytes() throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let commit = ReportFileCommit(directory: dir)
        let url = try commit.write(validPDF, to: "rpt-1.pdf")
        XCTAssertEqual(try Data(contentsOf: url), validPDF)
        // no temp residue on success
        let names = try FileManager.default
            .contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(names, ["rpt-1.pdf"])
    }

    // 2. the failure cleanup: an INVALID document never reaches
    //    any name - and nothing is left behind
    func test_invalid_document_refused_with_zero_residue()
            throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let commit = ReportFileCommit(directory: dir)
        XCTAssertThrowsError(
            try commit.write(Data("not a pdf".utf8),
                             to: "rpt-bad.pdf")) { e in
            guard case ReportFileError.integrityFailed = e else {
                return XCTFail("wrong error: \(e)")
            }
        }
        // J20's red line: NO residue (neither the final nor a
        // temp - the unverified bytes never touched a name)
        let names = try FileManager.default
            .contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(names.isEmpty,
            "a refused document must leave nothing behind")
    }

    // 3. the integrity proof: each missing marker is its own
    //    typed refusal; the empty document refuses too
    func test_each_marker_is_checked() {
        XCTAssertThrowsError(
            try ReportFileCommit.verifyPDF(Data()))
        XCTAssertThrowsError(
            try ReportFileCommit.verifyPDF(
                Data("%%EOF\nstartxref\n9\n%%EOF\n".utf8)))
        XCTAssertThrowsError(
            try ReportFileCommit.verifyPDF(
                Data("%PDF-1.4\n1 0 obj\nendobj\n".utf8)))
        XCTAssertNoThrow(try ReportFileCommit.verifyPDF(
            validPDF))
    }

    // 4. the disk budget: an honest refusal BEFORE the bytes
    //    move (the injected probe pins the refusal; unknown
    //    capacity = 0 = refuse - never a silent mid-write ENOSPC)
    func test_disk_budget_refuses_before_writing() throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let commit = ReportFileCommit(
            directory: dir,
            freeBytesProvider: { 10 })   // 10 "free" bytes
        XCTAssertThrowsError(
            try commit.write(validPDF, to: "rpt-huge.pdf")) {
                e in
            guard case ReportFileError.diskFull(
                    let needed, let free) = e else {
                return XCTFail("wrong error: \(e)")
            }
            XCTAssertEqual(free, 10)
            XCTAssertGreaterThan(needed, free)
        }
        let names = try FileManager.default
            .contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(names.isEmpty,
            "the refused write moved zero bytes")
    }

    // 5. the crash-orphan sweep: temps die, finals survive
    func test_sweep_removes_only_the_temp_pattern() throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        // simulate a crashed attempt's orphan + a real final
        let orphan = dir.appendingPathComponent(
            ".tmp-abc-rpt-crash.pdf")
        try Data("half".utf8).write(to: orphan)
        let final = dir.appendingPathComponent("rpt-good.pdf")
        try validPDF.write(to: final)

        let removed = ReportFileCommit(directory: dir)
            .sweepOrphans()
        XCTAssertEqual(removed, 1)
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: orphan.path),
            "the crashed temp dies")
        XCTAssertEqual(try Data(contentsOf: final), validPDF,
            "the verified final survives the sweep untouched")
    }

    // 6. a failed attempt NEVER destroys a previous good file
    //    at the same name (the replace-item-at contract)
    func test_failed_attempt_keeps_the_old_good_file() throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let commit = ReportFileCommit(directory: dir)
        let name = "rpt-1.pdf"
        _ = try commit.write(validPDF, to: name)
        // the second attempt is INVALID - it must refuse and
        // leave the first good file intact
        XCTAssertThrowsError(
            try commit.write(Data("garbage".utf8), to: name))
        let names = try FileManager.default
            .contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(names, [name])
        XCTAssertEqual(
            try Data(contentsOf:
                dir.appendingPathComponent(name)), validPDF,
            "the previous verified report survives")
    }
}
