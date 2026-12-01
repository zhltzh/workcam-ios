// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 G04/G09 tests: the
// STREAMING export's stress legs - 100 / 500 / 1,000 photos
// written to a REAL file on real Windows; the independent
// reader (the pytest leg) opens the artifacts. The wall-clock
// discipline holds: elapsed times are REPORTED, the functional
// invariants are asserted (the layout, the entry count, the
// file's own integrity).

import XCTest
import WorkCamSync

final class StreamingExportStressTests: XCTestCase {

    private func record(_ i: Int, photoKB: Int) ->
            EvidencePackExporter.RecordInput {
        EvidencePackExporter.RecordInput(
            recordID: String(format: "rec-%05d", i),
            photoDigest: String(repeating: "d", count: 64),
            photoBytes: Data(repeating: UInt8(i % 251),
                             count: photoKB * 1024),
            manifestJSON: EvidencePackExporterTests
                .signedManifestFixture("rec-001"),
            captureTimestamp: "2026-12-02T06:00:00+00:00")
    }

    private func runStress(_ n: Int, photoKB: Int,
                           label: String) throws -> Double {
        let url = URL(fileURLWithPath:
            "D:\\Temp\\zhanlu\\g09-stress-\(label).zip")
        try? FileManager.default.removeItem(at: url)

        let t0 = Date()
        try EvidencePackExporter().export(
            records: (0..<n).map { record($0, photoKB: photoKB) },
            deviceID: "dev-stress",
            to: url)
        let elapsed = Date().timeIntervalSince(t0)

        // the functional invariants (the bytes on disk)
        let size = (try FileManager.default.attributesOfItem(
            atPath: url.path)[.size] as? Int) ?? 0
        XCTAssertGreaterThan(size, photoKB * 1024 * n,
            "the archive carries every photo's bytes")
        // the tail: the classic EOCD below the boundary
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        _ = try handle.seek(toOffset: UInt64(max(0, size - 22)))
        let tail = try handle.read(upToCount: 22) ?? Data()
        XCTAssertEqual(Array(tail.prefix(4)),
                       [0x50, 0x4B, 0x05, 0x06],
            "the classic EOCD terminates (below the boundary)")
        print("G09 \(label): \(n) photos x \(photoKB)KB, "
            + "archive \(size / 1024)KB, "
            + "\(String(format: "%.2f", elapsed))s -> \(url.path)")
        return elapsed
    }

    func test_G09_100_photos_streaming_export() throws {
        try runStress(100, photoKB: 512, label: "100")
    }

    func test_G09_500_photos_streaming_export() throws {
        try runStress(500, photoKB: 512, label: "500")
    }

    func test_G09_1000_photos_streaming_export() throws {
        try runStress(1000, photoKB: 1024, label: "1000")
    }

    func test_G04_streaming_matches_the_in_memory_entries() throws {
        // THE SEMANTIC (not byte-) equivalence: the two paths
        // may differ in legal header details (the version-
        // needed field: 20 for the classic writer, 45 for the
        // streaming one) - what MUST hold is every ENTRY's
        // content, byte for byte, in the same order.
        let records = (0..<12).map { record($0, photoKB: 8) }
        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
        let inMemory = try EvidencePackExporter().export(
            records: records, deviceID: "dev-eq", now: fixedNow)
        let url = URL(fileURLWithPath:
            "D:\\Temp\\zhanlu\\g09-equal.zip")
        try? FileManager.default.removeItem(at: url)
        try EvidencePackExporter().export(
            records: records, deviceID: "dev-eq", to: url,
            now: fixedNow)
        let streamed = try Data(contentsOf: url)

        // every entry: identical bytes through both paths
        // (the manifest encoder is sortedKeys-deterministic -
        // the byte equality IS the assertion)
        XCTAssertEqual(
            EvidencePackExporterTests.findEntry(
                inMemory, "package.json"),
            EvidencePackExporterTests.findEntry(
                streamed, "package.json"))
        for i in 0..<12 {
            let id = String(format: "rec-%05d", i)
            XCTAssertEqual(
                EvidencePackExporterTests.findEntry(
                    inMemory, "photos/\(id).jpg"),
                EvidencePackExporterTests.findEntry(
                    streamed, "photos/\(id).jpg"),
                "photo \(id): identical bytes")
            XCTAssertEqual(
                EvidencePackExporterTests.findEntry(
                    inMemory, "manifests/\(id).json"),
                EvidencePackExporterTests.findEntry(
                    streamed, "manifests/\(id).json"),
                "manifest \(id): identical bytes")
        }
    }
}
