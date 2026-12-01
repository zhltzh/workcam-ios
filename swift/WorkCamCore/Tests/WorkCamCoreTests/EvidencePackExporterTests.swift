// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 I08 tests: the
// evidence-package exporter - REAL Windows execution + the
// INDEPENDENT verification (the W018 CLI, the product's own
// public verifier, reads the ACTUAL exported bytes).

import XCTest
import WorkCamSync
import WorkCamEvidence

final class EvidencePackExporterTests: XCTestCase {

    /// A minimal JSON value for decoded-field assertions.
    enum JSONValueX: Codable, Equatable {
        case string(String)
        case number(Double)
        case bool(Bool)
        case null
        case array([JSONValueX])
        case object([String: JSONValueX])

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .null }
            else if let b = try? c.decode(Bool.self) {
                self = .bool(b)
            } else if let n = try? c.decode(Double.self) {
                self = .number(n)
            } else if let s = try? c.decode(String.self) {
                self = .string(s)
            } else if let a = try? c.decode([JSONValueX].self) {
                self = .array(a)
            } else if let o = try? c.decode(
                    [String: JSONValueX].self) {
                self = .object(o)
            } else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: [], debugDescription:
                        "unsupported JSON value"))
            }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .string(let s): try c.encode(s)
            case .number(let n): try c.encode(n)
            case .bool(let b): try c.encode(b)
            case .null: try c.encodeNil()
            case .array(let a): try c.encode(a)
            case .object(let o): try c.encode(o)
            }
        }

        var stringValue: String? {
            if case .string(let s) = self { return s }
            return nil
        }

        var arrayValue: [JSONValueX] {
            if case .array(let a) = self { return a }
            return []
        }

        var dictValue: [String: JSONValueX] {
            if case .object(let o) = self { return o }
            return [:]
        }
    }

    static let artifactDir =
        "D:\\Temp\\zhanlu\\i08-pack"
    static let artifactZip =
        "D:\\Temp\\zhanlu\\i08-pack.zip"

    private func record(_ id: String, bytes: Data) ->
            EvidencePackExporter.RecordInput {
        EvidencePackExporter.RecordInput(
            recordID: id,
            photoDigest: Self.fixturePhotoHash(),
            photoBytes: bytes,
            manifestJSON: Self.signedManifestFixture(id),
            captureTimestamp: "2026-12-01T14:00:00+00:00")
    }

    /// The record's OWN signed SignatureManifest fixture (each
    /// record carries its own signature over its own record_id
    /// - the verifier checks exactly this binding).
    static func signedManifestFixture(_ recordID: String) -> Data {
        let url = Bundle.module.url(
            forResource: "i08-signed-\(recordID)",
            withExtension: "json")!
        return try! Data(contentsOf: url)
    }

    /// The fixture's photo bytes (the manifests sign this
    /// hash - the two files travel as a self-consistent pair).
    static func fixturePhotoBytes() -> Data {
        let url = Bundle.module.url(
            forResource: "i08-fixture-photo",
            withExtension: "b64")!
        let b64 = try! String(
            decoding: Data(contentsOf: url), as: UTF8.self)
        return Data(base64Encoded:
            b64.trimmingCharacters(in: .whitespacesAndNewlines))!
    }

    /// The fixture photo's TRUE SHA-256 (the manifests sign
    /// exactly this hash - computed with the package's own
    /// verified portable implementation, the same one the
    /// digest store uses).
    static func fixturePhotoHash() -> String {
        AtomicFile.sha256Hex(fixturePhotoBytes())
    }

    func test_I08_export_produces_the_w018_layout() throws {
        let exporter = EvidencePackExporter()
        let fixturePhoto = Self.fixturePhotoBytes()
        let archive = try exporter.export(records: [
            record("rec-001", bytes: fixturePhoto),
            record("rec-002", bytes: fixturePhoto),
        ], deviceID: "dev-export-test")

        // the on-disk artifacts for the independent verifier
        let zipURL = URL(fileURLWithPath: Self.artifactZip)
        try archive.write(to: zipURL)

        // the package layout lives inside the archive: the
        // classic layer (6 entries) + the exact W018 names
        XCTAssertFalse(archive.contains(
            Data([0x50, 0x4B, 0x06, 0x06])),
            "below the boundary the classic layer holds")
        // package.json carries the verifier's contract fields
        // (decoded - never string-matched against encoder order)
        let pkgJSON = try XCTUnwrap(Self.findEntry(archive,
            "package.json"))
        let pkg = try JSONDecoder().decode(
            [String: JSONValueX].self, from: pkgJSON)
        XCTAssertEqual(pkg["package_version"]?.stringValue, "1")
        XCTAssertEqual(pkg["device_id"]?.stringValue,
                       "dev-export-test")
        let recs = pkg["records"]?.arrayValue ?? []
        XCTAssertEqual(recs.count, 2)
        let r0 = recs[0].dictValue
        XCTAssertEqual(r0["photo_file"]?.stringValue,
                       "photos/rec-001.jpg")
        XCTAssertEqual(recs[1].dictValue["manifest_file"]?
            .stringValue, "manifests/rec-002.json")
        // the manifest is the REAL signed fixture, verbatim
        let m1 = try JSONDecoder().decode(
            [String: JSONValueX].self, from: XCTUnwrap(
                Self.findEntry(archive, "manifests/rec-001.json")))
        XCTAssertEqual(m1["record_id"]?.stringValue, "rec-001")
        let sig = m1["signature"]?.stringValue ?? ""
        XCTAssertFalse(sig.isEmpty,
            "the record manifest carries its REAL signature")
        // the photo bytes are in the package verbatim
        let p2 = try XCTUnwrap(Self.findEntry(archive,
            "photos/rec-002.jpg"))
        XCTAssertEqual(p2, Self.fixturePhotoBytes())
    }

    func test_I08_unsigned_record_refuses() {
        // THE RED LINE, enforced at export: a capture without a
        // signature never enters an evidence package (the
        // verifier's contract demands one; fabricating it is
        // the red line - so the unsigned record REFUSES)
        let unsignedManifest = Data(
            #"{"version":"1.1","record_id":"x","photo_hash":"h"}"#
                .utf8)
        let input = EvidencePackExporter.RecordInput(
            recordID: "rec-unsigned",
            photoDigest: String(repeating: "d", count: 64),
            photoBytes: Data("p".utf8),
            manifestJSON: unsignedManifest,
            captureTimestamp: "2026-12-01T14:00:00+00:00")
        XCTAssertThrowsError(
            try EvidencePackExporter().export(
                records: [input], deviceID: "dev-x")) { e in
            guard case EvidencePackExporter.ExportProblem
                    .unsignedRecord("rec-unsigned") = e else {
                return XCTFail("wrong error: \(e)")
            }
        }
    }

    func test_I08_empty_export_refuses() {
        XCTAssertThrowsError(
            try EvidencePackExporter().export(
                records: [], deviceID: "x"),
            "the empty package refuses - no empty evidence")
    }

    func test_I08_boundary_selects_zip64() throws {
        // OVER the classic boundary -> the Zip64 layer (the
        // exporter's own rule; the layout inside stays W018's)
        let records = (0...34_000).map { i in
            EvidencePackExporter.RecordInput(
                recordID: String(format: "rec-%06d", i),
                photoDigest: String(
                    repeating: "c", count: 64),
                photoBytes: Data([UInt8(i % 251)]),
                manifestJSON: Self.signedManifestFixture(
                    "rec-001"),
                captureTimestamp:
                    "2026-12-01T14:00:00+00:00")
        }
        let archive = try EvidencePackExporter().export(
            records: records, deviceID: "dev-boundary")
        XCTAssertTrue(archive.contains(
            Data([0x50, 0x4B, 0x06, 0x06])),
            "over the boundary the archive IS Zip64")
        print("I08 boundary export: \(records.count) records, "
            + "\(archive.count) bytes")
    }

    /// Locate one STORED entry's bytes by name (the minimal
    /// reader for the tests' own assertions; shared with the
    /// stress suite - the INDEPENDENT verifier is the pytest
    /// leg).
    static func findEntry(_ archive: Data, _ name: String)
            -> Data? {
        let nameBytes = Array(name.utf8)
        var i = 0
        let bytes = [UInt8](archive)
        while i + 4 <= bytes.count {
            // local file header magic PK\x03\x04
            if bytes[i] == 0x50, bytes[i+1] == 0x4B,
               bytes[i+2] == 0x03, bytes[i+3] == 0x04 {
                let nameLen = Int(bytes[i+26]) | Int(bytes[i+27]) << 8
                let extraLen = Int(bytes[i+28]) | Int(bytes[i+29]) << 8
                let dataStart = i + 30 + nameLen + extraLen
                guard i + 30 + nameLen <= bytes.count,
                      dataStart <= bytes.count else { return nil }
                let entryName = Array(bytes[(i+30)..<(i+30+nameLen)])
                if entryName == nameBytes {
                    // STORED: the sizes in the header are the
                    // truth (below 4GB they always are here)
                    let size = Int(bytes[i+18]) | Int(bytes[i+19]) << 8
                        | Int(bytes[i+20]) << 16
                        | Int(bytes[i+21]) << 24
                    guard dataStart + size <= bytes.count else {
                        return nil
                    }
                    return Data(bytes[dataStart..<(dataStart+size)])
                }
                // skip to the next header via this entry's size
                let size = Int(bytes[i+18]) | Int(bytes[i+19]) << 8
                    | Int(bytes[i+20]) << 16
                    | Int(bytes[i+21]) << 24
                i = dataStart + size
            } else {
                i += 1
            }
        }
        return nil
    }
}
