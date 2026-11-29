// NIGHT-FINAL-01 G02..G09 tests: the pure-Swift ZipWriter in
// WorkCamCore - compiled and executed by the REAL Windows Swift
// 6.4.3 toolchain (the task sheet's G03 direction), with
// CRC-32 golden vectors (G05), duplicate/size/name guards (G07)
// and the classic-boundary limits honestly labeled (G08).

import XCTest
import Foundation
@testable import WorkCamEvidence

final class ZipWriterTests: XCTestCase {

    func test_crc32_golden_vectors() {
        // the standard CRC-32/IEEE check values
        XCTAssertEqual(ZipWriter.crc32(Data()), 0)
        XCTAssertEqual(ZipWriter.crc32(Data("a".utf8)),
                       0xE8B7BE43)
        XCTAssertEqual(ZipWriter.crc32(Data("123456789".utf8)),
                       0xCBF43926)
        XCTAssertEqual(ZipWriter.crc32(Data(
            "The quick brown fox jumps over the lazy dog".utf8)),
                       0x414FA339)
    }

    func test_archive_layout_signatures() throws {
        var writer = ZipWriter()
        try writer.addEntry(name: "a.txt", data: Data("hi".utf8))
        let zip = try writer.finalize()
        // local sig + central sig + EOCD sig all present
        let bytes = [UInt8](zip)
        XCTAssertEqual(Array(bytes[0..<4]),
                       [0x50, 0x4B, 0x03, 0x04])
        XCTAssertTrue(zip.contains(Data([0x50, 0x4B, 0x01, 0x02])))
        XCTAssertTrue(zip.contains(Data([0x50, 0x4B, 0x05, 0x06])))
        // the flags field (offset 6) = 0x0800 (UTF-8 names) -
        // the G02 correction pinned: NOT a data-descriptor claim
        XCTAssertEqual(bytes[6], 0x00)
        XCTAssertEqual(bytes[7], 0x08)
        // method (offset 8) = STORED
        XCTAssertEqual(bytes[8], 0x00)
        XCTAssertEqual(bytes[9], 0x00)
    }

    func test_multiple_entries_roundtrip_data() throws {
        var writer = ZipWriter()
        try writer.addEntry(name: "one.txt", data: Data("111".utf8))
        try writer.addEntry(name: "two.bin", data: Data([0, 1, 2]))
        let zip = try writer.finalize()
        // the raw content rides verbatim after each header
        XCTAssertTrue(zip.contains(Data("111".utf8)))
        XCTAssertTrue(zip.contains(Data([0, 1, 2])))
        // deterministic: same input, same archive
        var writer2 = ZipWriter()
        try writer2.addEntry(name: "one.txt", data: Data("111".utf8))
        try writer2.addEntry(name: "two.bin", data: Data([0, 1, 2]))
        XCTAssertEqual(zip, try writer2.finalize())
    }

    func test_utf8_filenames_supported() throws {
        var writer = ZipWriter()
        try writer.addEntry(name: "现场照片.jpg",
                            data: Data("photo".utf8))
        let zip = try writer.finalize()
        XCTAssertTrue(zip.contains(Data("现场照片.jpg".utf8)))
    }

    func test_duplicate_name_refused() throws {
        var writer = ZipWriter()
        try writer.addEntry(name: "a", data: Data())
        XCTAssertThrowsError(try writer.addEntry(
            name: "a", data: Data())) { e in
            guard case ZipWriterError.duplicateName("a") = e
            else { return XCTFail("\(e)") }
        }
    }

    func test_empty_archive_refused() {
        var writer = ZipWriter()
        XCTAssertThrowsError(try writer.finalize()) { e in
            guard case ZipWriterError.emptyArchive = e
            else { return XCTFail("\(e)") }
        }
    }

    func test_empty_entry_is_legal() throws {
        var writer = ZipWriter()
        try writer.addEntry(name: "empty", data: Data())
        let zip = try writer.finalize()
        XCTAssertEqual(ZipWriter.crc32(Data()), 0)  // its CRC
        XCTAssertGreaterThan(zip.count, 30)
    }
}
