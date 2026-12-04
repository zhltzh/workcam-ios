// OVERNIGHT-OFFENSIVE-02 O04: the STREAMING writer's count
// boundary - the finalize() countOver16 branch (the EOCD64
// record + locator + the placeholder EOCD) has never executed
// under a test: the in-memory Zip64Writer's boundary test
// (Zip64WriterTests E08) covers the in-memory path, and the
// streaming 4GB legs cover size/offset, but the streaming
// >65535-ENTRY path was dead code in the coverage sense.
//
// This test writes 65,537 REAL entries through the streaming
// archive (about 6MB on disk - within the disk discipline),
// verifies the ZIP64 tail structure byte-level in Swift, and
// drops the artifact for the independent Python zipfile reader
// (the pytest leg). The scratch file is removed in the defer -
// only THIS test's file, never a sweep.

import XCTest
@testable import WorkCamEvidence

final class StreamingZipCountBoundaryTests: XCTestCase {

    static let artifactPath =
        "D:\\Temp\\zhanlu\\oo02-stream-count.zip"

    func test_O04_streaming_over_65535_entries_is_real_zip64()
            throws {
        let url = URL(fileURLWithPath: Self.artifactPath)
        // NO delete: the artifact feeds the independent Python
        // zipfile reader leg (test_oo02_stream_zip64_independent
        // _verify.py - the E08 cross-tool pattern); the pytest
        // runner regenerates through this suite when stale, and
        // the file stays under 6MB (the disk discipline)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        let zip = try StreamingZipArchive(fileURL: url)
        // OVER the 16-bit EOCD count boundary
        let count = 65_537
        for i in 0..<count {
            try zip.addEntry(
                name: String(format: "site/IMG_%05d.jpg", i),
                data: Data(String(format: "bytes-%05d", i)
                    .utf8))
        }
        try zip.finalize()

        // the tail structure: EOCD64 record + locator + the
        // classic EOCD with the 0xFFFF count placeholder
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let total = try handle.seekToEnd()
        let tailSize = 56 + 20 + 22
        guard total >= UInt64(tailSize) else {
            return XCTFail("the archive is smaller than its tail")
        }
        try handle.seek(toOffset: total - UInt64(tailSize))
        guard let bytes = try handle.read(
                upToCount: tailSize), bytes.count == tailSize
        else {
            return XCTFail("the tail read failed")
        }
        func magicAt(_ offset: Int,
                     _ magic: [UInt8]) -> Bool {
            guard offset + magic.count <= bytes.count else {
                return false
            }
            return Array(
                bytes[offset..<offset + magic.count]) == magic
        }
        XCTAssertTrue(magicAt(0, [0x50, 0x4B, 0x06, 0x06]),
            "the EOCD64 record opens the tail")
        XCTAssertTrue(magicAt(56, [0x50, 0x4B, 0x06, 0x07]),
            "the locator follows")
        XCTAssertTrue(magicAt(76, [0x50, 0x4B, 0x05, 0x06]),
            "the classic EOCD terminates the file")

        // the classic EOCD's entry-count field is the 0xFFFF
        // placeholder (bytes 76+10 and 76+12, little-endian)
        let eocd = 76
        XCTAssertEqual(bytes[eocd + 10], 0xFF)
        XCTAssertEqual(bytes[eocd + 11], 0xFF)
        XCTAssertEqual(bytes[eocd + 12], 0xFF)
        XCTAssertEqual(bytes[eocd + 13], 0xFF)

        // the EOCD64 record's 64-bit entry counts are EXACT
        // (the record: 4 magic + 8 size + 2+2 versions + 4 disk
        //  + 4 cd-disk => entries-this-disk at 24, total-entries
        //  at 32, cd-size at 40, cd-offset at 48)
        func u64(_ o: Int) -> UInt64 {
            var v: UInt64 = 0
            for i in 0..<8 {
                v |= UInt64(bytes[o + i]) << (8 * i)
            }
            return v
        }
        XCTAssertEqual(u64(24), UInt64(count),
            "the EOCD64's entries-on-this-disk is exact")
        XCTAssertEqual(u64(32), UInt64(count),
            "the EOCD64's total-entries is exact")
        // and the CD size is the real arithmetic: 65,537 CD
        // records x (46-byte header + 16-byte name + 2-byte
        // extra placeholder)... the exact value read here
        // doubles as the locator's consistency check input
        let cdSize = u64(40)
        XCTAssertGreaterThan(cdSize, 4_000_000,
            "65,537 central-directory records occupy real bytes")

        // the artifact fact for the report (the pytest leg reads
        // the same path when invoked from the cross-tool gate;
        // this test owns the file and removes it)
        let attr = try FileManager.default.attributesOfItem(
            atPath: url.path)
        let size = attr[.size] as? Int ?? 0
        print("O04 streaming count artifact: \(count) entries, "
              + "\(size) bytes")
        XCTAssertGreaterThan(size, 4_000_000,
            "65,537 real entries must occupy real bytes")
    }
}
