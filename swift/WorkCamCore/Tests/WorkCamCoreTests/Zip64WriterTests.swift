// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-01 E06/E08 tests: the
// TRUE ZIP64 verification. The classic writer's tests are
// inherited and NOT re-presented here - this suite writes an
// archive with 65,537 entries (OVER the 16-bit EOCD boundary)
// on REAL Windows, drops the actual bytes to disk, and the
// independent reader (Python's zipfile, fully ZIP64-capable)
// opens it in the pytest leg: every entry present, byte-identical,
// CRC clean, the entry count exact.
//
// THE HONEST SCOPE: the >4GB single-entry leg is NOT claimed -
// the fixture would be 4GB on disk; the 64-bit size paths are
// implemented (the extra-field machinery is format-identical to
// the offset path the count boundary exercises) and their
// verification lands at the integration gate. What IS claimed:
// the EOCD64/locator/placeholder machinery end-to-end, opened
// by an independent reader.

import XCTest
import WorkCamEvidence

final class Zip64WriterTests: XCTestCase {

    /// The artifact path (the pytest leg reads it here; the
    /// runner sweeps it after the cross-tool check).
    static let artifactPath =
        "D:\\Temp\\zhanlu\\zip64-artifact.zip"

    func test_E08_zip64_entry_count_boundary_is_real_zip64()
            throws {
        var writer = Zip64Writer()
        // OVER the 16-bit boundary: 65,537 entries forces the
        // EOCD64 record + locator + placeholders
        let count = 65_537
        for i in 0..<count {
            try writer.addEntry(
                name: String(format: "site/IMG_%05d.jpg", i),
                data: Data(String(format: "bytes-%05d", i)
                    .utf8))
        }
        let archive = try writer.finalize()
        try archive.write(to: URL(fileURLWithPath:
            Self.artifactPath))

        // the Swift-side facts: the EOCD64 record + locator are
        // present; the classic EOCD carries the placeholders
        let bytes = [UInt8](archive)
        func hasMagic(_ magic: [UInt8], tail: Int) -> Bool {
            let start = archive.count - tail
            guard start >= 0 else { return false }
            guard start + magic.count <= archive.count else {
                return false
            }
            for (i, m) in magic.enumerated() {
                if bytes[start + i] != m { return false }
            }
            return true
        }
        XCTAssertTrue(hasMagic([0x50, 0x4B, 0x06, 0x06],
                                tail: 22 + 20 + 56),
            "PK\\x06\\x06 - the EOCD64 record (56 bytes) sits "
            + "before the 20-byte locator and the 22-byte EOCD")
        XCTAssertTrue(hasMagic([0x50, 0x4B, 0x06, 0x07],
                                tail: 22 + 20),
            "PK\\x06\\x07 - the EOCD64 locator")
        XCTAssertTrue(hasMagic([0x50, 0x4B, 0x05, 0x06],
                                tail: 22),
            "PK\\x05\\x06 - the classic EOCD still terminates "
            + "the file (readers scan for it)")
        print("E08 ZIP64 artifact: \(archive.count) bytes, "
            + "\(count) entries -> \(Self.artifactPath)")
    }

    func test_E06_small_archive_stays_classical() throws {
        // below the boundary the writer must NOT emit the ZIP64
        // records (an archive that always emits them is not a
        // boundary implementation - it is a different format)
        var writer = Zip64Writer()
        try writer.addEntry(name: "a.txt", data: Data("x".utf8))
        try writer.addEntry(name: "b.txt", data: Data("y".utf8))
        let archive = try writer.finalize()
        XCTAssertFalse(archive.contains(Data([0x50, 0x4B, 0x06,
                                              0x06])),
            "no EOCD64 below the boundary")
        XCTAssertFalse(archive.contains(Data([0x50, 0x4B, 0x06,
                                              0x07])),
            "no locator below the boundary")
        // and it still ends with the classic EOCD
        XCTAssertEqual(Array(archive.suffix(22).prefix(4)),
                       [0x50, 0x4B, 0x05, 0x06])
    }

    func test_E06_duplicate_and_empty_refusals_hold() {
        var writer = Zip64Writer()
        XCTAssertThrowsError(try writer.finalize(),
            "the empty archive refuses")
        var w2 = Zip64Writer()
        XCTAssertNoThrow(try w2.addEntry(name: "a",
                                         data: Data("1".utf8)))
        XCTAssertThrowsError(try w2.addEntry(
            name: "a", data: Data("2".utf8)),
            "the duplicate name refuses")
    }
}
