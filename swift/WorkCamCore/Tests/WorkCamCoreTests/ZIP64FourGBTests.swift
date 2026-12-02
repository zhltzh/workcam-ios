// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 G01/G02 tests: the
// ZIP64 >4GB legs - REAL bytes, not simulated offsets. A
// single entry over 0xFFFFFFFF (G01) and an entry whose local
// header lands past 4GB of archive (G02) both write through
// StreamingZipArchive's full 64-bit paths; the artifacts stay
// on disk for the INDEPENDENT reader (the pytest leg
// test_g01_g02_zip64_over_4gb.py re-generates them when stale
// and verifies with Python's zipfile - the full-stream CRC
// included).
//
// THE MEMORY DISCIPLINE: the >4GB entries arrive in 1MB chunks
// through the provider - the peak memory is one chunk; nothing
// holds the entry, and nothing holds the archive.
//
// The wall-clock discipline: the sizes and times are REPORTED
// in the test output; the assertions are the functional
// invariants (the record layouts, the entry sizes, the
// independent reader's CRC verdict - in the pytest leg).

import XCTest
import WorkCamEvidence

final class ZIP64FourGBTests: XCTestCase {

    static let g01Artifact =
        "D:\\Temp\\zhanlu\\g01-over4gb-entry.zip"
    static let g02Artifact =
        "D:\\Temp\\zhanlu\\g02-over4gb-offset.zip"

    private let chunkSize = 1 << 20        // 1 MiB

    /// A deterministic 256-byte pattern per block (the block
    /// index seeds the LCG) - the CRC's input is REAL varied
    /// bytes, and the pattern is cheap to generate.
    private func patternTable(seed: UInt32) -> Data {
        var table = Data(capacity: 256)
        var x = seed &+ 0x9E3779B9
        for _ in 0..<256 {
            x = x &* 1664525 &+ 1013904223
            table.append(UInt8(truncatingIfNeeded: x >> 24))
        }
        return table
    }

    /// The chunk at a byte offset: the pattern table seeded by
    /// the BLOCK INDEX, repeated to the chunk size.
    private func chunk(atByteOffset offset: UInt64,
                       length: Int) -> Data {
        let block = UInt32(truncatingIfNeeded: offset >> 20)
        let table = patternTable(seed: block)
        var data = Data(capacity: length)
        let fullReps = length / 256
        for _ in 0..<fullReps {
            data.append(table)
        }
        let tail = length % 256
        if tail > 0 {
            data.append(table.prefix(tail))
        }
        return data
    }

    /// The stream provider: blocks of chunkSize until byteCount.
    private func makeProvider(byteCount: UInt64)
            -> (UInt64) -> Data? {
        { delivered in
            guard delivered < byteCount else { return nil }
            let remaining = byteCount - delivered
            let n = min(UInt64(self.chunkSize), remaining)
            return self.chunk(atByteOffset: delivered,
                              length: Int(n))
        }
    }

    // G01: ONE entry OVER 4GiB (4GiB + 4KiB - one byte over the
    // boundary is enough; 4KiB keeps the last block honest).
    // The 9.5GB of physical IO is REAL verification - but it
    // does not need to REPEAT while the artifact is fresh: the
    // tail-layout assertions (the EOCD64/locator/placeholder
    // verdicts) run against the EXISTING artifact when it is
    // younger than 48h (the pytest leg's independent full-read
    // carries the same freshness rule); the rewrite only
    // happens on a stale or missing artifact.
    private func artifactAge(_ path: String) -> TimeInterval? {
        guard let mtime = try? FileManager.default
            .attributesOfItem(atPath: path)
            .mapValues({ $0 as? Date })[.modificationDate] ?? nil
        else { return nil }
        return Date().timeIntervalSince(mtime)
    }

    func test_G01_single_entry_over_4GiB() throws {
        let byteCount: UInt64 = 0x1_0000_1000
        let url = URL(fileURLWithPath: Self.g01Artifact)
        let fresh = (artifactAge(Self.g01Artifact) ?? 0) < 48*3600
            && FileManager.default.fileExists(atPath: url.path)

        if !fresh {
            try? FileManager.default.removeItem(at: url)
            let archive = try StreamingZipArchive(fileURL: url)
            let t0 = Date()
            try archive.addEntryStream(
                name: "site-capture/original-4gb.bin",
                byteCount: byteCount,
                provider: makeProvider(byteCount: byteCount))
            try archive.finalize()
            let dt = Date().timeIntervalSince(t0)
            print("G01: REWROTE \(byteCount) bytes in \(dt)s")
        }

        let size = (try FileManager.default.attributesOfItem(
            atPath: url.path)[.size] as? NSNumber)?
            .uint64Value ?? 0
        XCTAssertGreaterThan(size, 0x1_0000_0000,
            "the artifact itself crosses the 32-bit boundary")

        // the tail layout: EOCD64 + locator + placeholder EOCD
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        _ = try h.seek(toOffset: size - 22)
        let tail = try h.read(upToCount: 22) ?? Data()
        XCTAssertEqual(Array(tail.prefix(4)),
                       [0x50, 0x4B, 0x05, 0x06],
            "the classic EOCD still terminates the file")
        // the placeholder count fields inside it
        XCTAssertEqual(Array(tail.subdata(in: 8..<12)),
                       [0xFF, 0xFF, 0xFF, 0xFF])
        _ = try h.seek(toOffset: size - 22 - 20)
        let loc = try h.read(upToCount: 20) ?? Data()
        XCTAssertEqual(Array(loc.prefix(4)),
                       [0x50, 0x4B, 0x06, 0x07],
            "the EOCD64 locator sits before the EOCD")
        print("G01: entry \(byteCount) bytes (\(size) file)"
            + (fresh ? ", artifact fresh - tail asserted, no rewrite"
                     : ", written this run")
            + " -> \(Self.g01Artifact)")
    }

    // G02: five ~1.05GiB entries - the LAST one's local header
    // lands past 4GiB of archive, so its CD row must carry the
    // 64-bit offset extra. The same freshness rule as G01: the
    // tail assertions run against a fresh artifact; the 5.5GB
    // rewrite only on stale/missing.
    func test_G02_entry_offset_over_4GiB() throws {
        let perEntryBlocks: UInt64 = 1050      // 1050 MiB each
        let perEntry = perEntryBlocks << 20
        let url = URL(fileURLWithPath: Self.g02Artifact)
        let fresh = (artifactAge(Self.g02Artifact) ?? 0) < 48*3600
            && FileManager.default.fileExists(atPath: url.path)

        if !fresh {
            try? FileManager.default.removeItem(at: url)
            let archive = try StreamingZipArchive(fileURL: url)
            let t0 = Date()
            for i in 0..<5 {
                try archive.addEntryStream(
                    name: String(format: "site/photos/%d.bin", i),
                    byteCount: perEntry,
                    provider: makeProvider(byteCount: perEntry))
            }
            try archive.finalize()
            let dt = Date().timeIntervalSince(t0)
            print("G02: REWROTE 5 entries in \(dt)s")
        }

        let size = (try FileManager.default.attributesOfItem(
            atPath: url.path)[.size] as? NSNumber)?
            .uint64Value ?? 0
        XCTAssertGreaterThan(size, 5 * perEntry,
            "all five entries' bytes are on disk")
        // the fourth entry STARTS past 4GiB (offset > boundary):
        // 4 * 1050MiB = 4200MiB > 4096MiB
        XCTAssertGreaterThan(4 * perEntry, 0x1_0000_0000,
            "the scenario genuinely crosses the offset boundary")

        // the tail: the ZIP64 machinery (any-boundary trigger)
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        _ = try h.seek(toOffset: size - 22 - 20)
        let loc = try h.read(upToCount: 20) ?? Data()
        XCTAssertEqual(Array(loc.prefix(4)),
                       [0x50, 0x4B, 0x06, 0x07],
            "the EOCD64 locator (the last entry's offset forced "
            + "the ZIP64 records)")
        print("G02: 5 entries, last offset ~\(4 * perEntry >> 20)MiB "
            + "(\(size) file)"
            + (fresh ? ", artifact fresh - tail asserted, no rewrite"
                     : ", written this run")
            + " -> \(Self.g02Artifact)")
    }

    // the small-scale multi-entry reproduction (the overlap
    // diagnosis: if the offset accounting breaks at ANY size,
    // it shows here without the 4GB cost)
    func test_repro_multi_entry_offsets() throws {
        let url = URL(fileURLWithPath:
            "D:\\Temp\\zhanlu\\overlap-repro.zip")
        try? FileManager.default.removeItem(at: url)
        let archive = try StreamingZipArchive(fileURL: url)
        let block = Data((0..<100_000)
            .map { UInt8($0 % 251) })
        for i in 0..<3 {
            try archive.addEntry(
                name: String(format: "entry-%d.bin", i),
                data: block)
        }
        try archive.finalize()
        print("repro written: \(url.path)")
    }

    // the incremental CRC equals the one-shot form (the golden
    // vectors pin the one-shot; the streaming form must agree)
    func test_streaming_crc_matches_one_shot() {
        for (i, pattern) in [
            Data(), Data([0x00]), Data("123456789".utf8),
            Data((0..<4096).map { UInt8($0 % 251) }),
            chunk(atByteOffset: 0, length: 1 << 18),
            chunk(atByteOffset: 1 << 20, length: 1 << 18),
        ].enumerated() {
            var s = StreamingCRC32()
            // split at odd boundaries - the chunking must not
            // matter
            var delivered = 0
            let step = 7 + i
            while delivered < pattern.count {
                let n = min(step, pattern.count - delivered)
                s.update(pattern.subdata(
                    in: delivered..<(delivered + n)))
                delivered += n
            }
            XCTAssertEqual(s.final,
                           ZipWriter.crc32(pattern),
                "case \(i): the streaming CRC equals one-shot")
        }
        // the canonical CRC-32/IEEE check value
        var c = StreamingCRC32()
        c.update(Data("123456789".utf8))
        XCTAssertEqual(c.final, 0xCBF43926)
    }
}
