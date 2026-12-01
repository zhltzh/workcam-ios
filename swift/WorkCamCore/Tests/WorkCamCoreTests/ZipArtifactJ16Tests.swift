// WORKCAM PRODUCT SOURCE - J16: the ZIP artifact's INDEPENDENT
// verification - the Swift ZipWriter writes a REAL .zip file to
// disk; the file is then opened by a DIFFERENT implementation
// (Python's zipfile, an independent reader) in the CI step that
// follows this test. The in-suite assertions pin the Swift-side
// facts; the cross-tool check is the J16 contract itself.

import XCTest
import WorkCamEvidence

final class ZipArtifactJ16Tests: XCTestCase {

    /// The artifact path (ASCII, stable - the independent reader
    /// finds it right here; the runner deletes it after the
    /// cross-tool check).
    static let artifactPath = "D:\\Temp\\zhanlu\\j16-artifact.zip"

    func test_j16_writes_a_real_zip_file_for_the_independent_reader()
            throws {
        var writer = ZipWriter()
        let manifest = Data(#"{"format":"evpack/2.0","photos":3}"#
            .utf8)
        try writer.addEntry(name: "manifest.json", data: manifest)
        // the UTF-8 flag leg: a non-ASCII name (G06)
        try writer.addEntry(
            name: "照片/IMG_0001.jpg",
            data: Data((0..<512).map { UInt8($0 % 251) }))
        try writer.addEntry(
            name: "evidence/photo-1.sha256",
            data: Data("aa11bb22cc33"
                .utf8))
        let archive = try writer.finalize()

        let url = URL(fileURLWithPath: Self.artifactPath)
        try archive.write(to: url)

        // the Swift-side facts (the independent reader verifies
        // the rest): the file exists, the magic + EOCD signature
        // are where an independent reader expects them
        let onDisk = try Data(contentsOf: url)
        XCTAssertEqual(onDisk.count, archive.count,
            "the bytes on disk are exactly the finalized archive")
        XCTAssertEqual(Array(onDisk.prefix(4)),
                       [0x50, 0x4B, 0x03, 0x04],
            "PK\\x03\\x04 - the local-file-header magic")
        // the EOCD record is the LAST 22 bytes (no comment); its
        // signature sits at count-22 - where every independent
        // reader scans for it
        let eocdStart = onDisk.count - 22
        let signature = onDisk.subdata(
            in: eocdStart..<(eocdStart + 4))
        XCTAssertEqual(Array(signature),
                       [0x50, 0x4B, 0x05, 0x06],
            "PK\\x05\\x06 - the EOCD magic an independent reader "
            + "scans for")
        print("J16 artifact written: \(Self.artifactPath) "
            + "(\(onDisk.count) bytes, 3 entries incl. UTF-8)")
    }
}
