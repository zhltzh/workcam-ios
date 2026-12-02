// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 G05 tests: the
// export interruption + IO failure matrix. An archive that was
// NEVER finalized has NO EOCD - every independent reader refuses
// it (the honest corrupt verdict, pinned by Python in the
// pytest twin); an IO failure mid-stream is the typed
// ioFailure (never a half-file masquerading as an archive).

import XCTest
import WorkCamEvidence

final class ExportInterruptionG05Tests: XCTestCase {

    private func makeProvider(
            byteCount: UInt64) -> (UInt64) throws -> Data? {
        var delivered: UInt64 = 0
        return { _ in
            guard delivered < byteCount else { return nil }
            let n = min(UInt64(64 * 1024), byteCount - delivered)
            delivered += n
            return Data(repeating: 0xAB, count: Int(n))
        }
    }

    // G05-a: the interrupted export - entries added, finalize
    // NEVER called - the file on disk has no EOCD and the
    // INDEPENDENT reader (pinned in the pytest twin) refuses it;
    // the Swift-side proof: the tail is NOT any EOCD signature
    func test_G05_interrupted_export_has_no_eocd() throws {
        let url = URL(fileURLWithPath:
            "D:\\Temp\\zhanlu\\g05-interrupted.zip")
        try? FileManager.default.removeItem(at: url)

        let archive = try StreamingZipArchive(fileURL: url)
        try archive.addEntryStream(
            name: "site-capture/original.bin",
            byteCount: 256 * 1024,
            provider: makeProvider(byteCount: 256 * 1024))
        // NO finalize - the crash happened right here

        // the partial file exists but ends mid-data: its tail
        // cannot be any EOCD signature
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        let size = (try FileManager.default.attributesOfItem(
            atPath: url.path)[.size] as? NSNumber)?
            .uint64Value ?? 0
        XCTAssertGreaterThan(size, 256 * 1024,
            "the bytes streamed to disk before the crash")
        _ = try h.seek(toOffset: 0)
        let head = try h.read(upToCount: 4) ?? Data()
        XCTAssertEqual(Array(head),
                       [0x50, 0x4B, 0x03, 0x04],
            "the local header magic is there - the file LOOKS "
            + "like it started life as an archive")
        // the mid-file EOCD64-class magics DO NOT terminate it
        // (an EOCD only exists after finalize - the reader's
        // scan-from-the-end finds nothing)
        _ = try h.seek(toOffset: size - 22)
        let tail = try h.read(upToCount: 22) ?? Data()
        XCTAssertFalse(tail.prefix(4).elementsEqual(
            [0x50, 0x4B, 0x05, 0x06]),
            "no classic EOCD at the tail - the interrupted "
            + "archive is honestly incomplete")
    }

    // G05-b: a SHORT provider is the typed refusal; an OVERLONG
    // one (defect #46 - the 566s unbounded write) refuses at the
    // FIRST excess chunk, never an unbounded disk write
    func test_G05_short_and_overlong_streams_refuse() throws {
        let url = URL(fileURLWithPath:
            "D:\\Temp\\zhanlu\\g05-short.zip")
        try? FileManager.default.removeItem(at: url)
        let archive = try StreamingZipArchive(fileURL: url)

        // short: one 64KiB block, then the provider ends
        XCTAssertThrowsError(
            try archive.addEntryStream(
                name: "entry.bin",
                byteCount: 1 << 20,
                provider: { delivered -> Data? in
                    delivered == 0
                        ? Data(repeating: 0xCD, count: 64 * 1024)
                        : nil
                })) { e in
            guard case StreamingZipError.shortStream(
                    let expected, let got) = e else {
                return XCTFail("wrong error: \(e)")
            }
            XCTAssertEqual(expected, 1 << 20)
            XCTAssertEqual(got, 64 * 1024)
        }

        // overlong: the provider NEVER ends - the first chunk
        // past the declared size is the typed refusal (found the
        // hard way: the first version of this test wrote the
        // disk for 566 seconds before dying on ENOSPC)
        let url2 = URL(fileURLWithPath:
            "D:\\Temp\\zhanlu\\g05-overlong.zip")
        try? FileManager.default.removeItem(at: url2)
        let archive2 = try StreamingZipArchive(fileURL: url2)
        XCTAssertThrowsError(
            try archive2.addEntryStream(
                name: "entry.bin",
                byteCount: 1 << 20,
                provider: { _ in
                    Data(repeating: 0xEF, count: 1 << 20)
                })) { e in
            guard case StreamingZipError.shortStream(
                    let expected, let got) = e else {
                return XCTFail("wrong error: \(e)")
            }
            XCTAssertEqual(expected, 1 << 20,
                "the declared size is the ceiling")
            XCTAssertGreaterThan(got, expected,
                "the refusal names the overlong total")
        }
    }

    // G05-c: writing to an unopenable path is the typed
    // ioFailure - never a crash, never a fabricated file
    func test_G05_unopenable_path_refuses() {
        // a path whose PARENT does not exist: createFile fails
        XCTAssertThrowsError(
            try StreamingZipArchive(fileURL: URL(fileURLWithPath:
                "Z:\\no-such-volume\\x\\no.zip"))) { e in
            guard case StreamingZipError.ioFailure = e else {
                return XCTFail("wrong error: \(e)")
            }
        }
    }

    // G05-d: the poisoned provider - an error MID-STREAM
    // propagates (the archive surface reports it; the file on
    // disk stays the honest partial)
    func test_G05_provider_error_propagates() throws {
        enum Boom: Error { case diskFull }
        let url = URL(fileURLWithPath:
            "D:\\Temp\\zhanlu\\g05-boom.zip")
        try? FileManager.default.removeItem(at: url)
        let archive = try StreamingZipArchive(fileURL: url)
        XCTAssertThrowsError(
            try archive.addEntryStream(
                name: "entry.bin",
                byteCount: 1 << 20,
                provider: { delivered -> Data? in
                    if delivered == 0 {
                        return Data(repeating: 0x11, count: 4096)
                    }
                    throw Boom.diskFull      // mid-stream
                })) { e in
            // the typed surface: the provider's error wrapped in
            // ioFailure, or the provider error itself - never a
            // silent partial success
            XCTAssertTrue(
                e is StreamingZipError || e is Boom,
                "the error surfaces: \(e)")
        }
    }
}
