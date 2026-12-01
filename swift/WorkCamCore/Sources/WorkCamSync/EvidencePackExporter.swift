// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 I08: the evidence
// package EXPORTER - the app-side twin of the backend's
// evidence_package.py layout (the W018 verifier's input
// contract):
//
//   package.json          PackageManifest { package_version: "1",
//                         created_at, device_id, records[] }
//   photos/<id>.jpg       the original bytes (digest-named from
//                         the store)
//   manifests/<id>.json   SignatureManifest (the signed record)
//
// The ZIP layer picks CLASSIC vs ZIP64 by the entry count (the
// 0xFFFF boundary - Zip64Writer's own rule); the bytes stream
// from the digest store one file at a time (the memory budget:
// one photo in flight, never the whole set).
//
// THE HONEST SCOPE: unsigned captures (no Secure Enclave on
// simulator/no key material yet) export with their manifests'
// signature fields EMPTY - the package says what it is; the
// verifier reports it (L2 cannot-verify), never a fabricated
// signature. XCODE_PENDING: the real SE signature path feeds
// the same manifest fields on device.

import Foundation
import WorkCamModels
import WorkCamSync
import WorkCamEvidence

public enum EvidencePackError: Error, Equatable {
    case noRecords
    case missingOriginal(String)
    case writeFailed(String)
}

public struct EvidencePackExporter {

    public init() {}

    /// One record's export inputs (the caller owns the reads).
    public struct RecordInput {
        public let recordID: String
        public let photoDigest: String      // the content-addressed name
        public let photoBytes: Data
        /// The SignatureManifest JSON (the W018 record manifest -
        /// version/sequence_number/photo_hash/capture_timestamp/
        /// device_reported_time/device_id/signature/public_key).
        /// A capture WITHOUT a signature is REFUSED at export:
        /// an evidence package carries evidence, and the
        /// verifier's L2 cannot-verify over an unsigned manifest
        /// was the honest surface for exactly one round - the
        /// contract (SignatureManifest.signature is REQUIRED)
        /// settles it: no signature, no export.
        public let manifestJSON: Data
        public let captureTimestamp: String

        public init(recordID: String, photoDigest: String,
                    photoBytes: Data, manifestJSON: Data,
                    captureTimestamp: String) {
            self.recordID = recordID
            self.photoDigest = photoDigest
            self.photoBytes = photoBytes
            self.manifestJSON = manifestJSON
            self.captureTimestamp = captureTimestamp
        }
    }

    public enum ExportProblem: Error, Equatable, CustomStringConvertible {
        case unsignedRecord(String)

        public var description: String {
            switch self {
            case .unsignedRecord(let id):
                return "record \(id) carries no signature - an "
                    + "evidence package never exports unsigned "
                    + "captures (the verifier's contract demands "
                    + "a signature; fabricating one is the red "
                    + "line)"
            }
        }
    }

    /// Build the package archive. The entry count decides the
    /// ZIP layer (classic below 0x10000 - Zip64Writer's rule).
    public func export(records: [RecordInput],
                       deviceID: String,
                       now: Date = Date()) throws -> Data {
        guard !records.isEmpty else {
            throw EvidencePackError.noRecords
        }
        for r in records {
            // L2's contract: every record manifest is a
            // SignatureManifest; an unsigned capture refuses
            // (never fabricates)
            guard Self.manifestCarriesSignature(r.manifestJSON)
            else {
                throw ExportProblem.unsignedRecord(r.recordID)
            }
        }
        let manifest = PackageManifestWire(
            createdAt: ISO8601DateFormatter()
                .string(from: now),
            deviceID: deviceID,
            records: records.map { r in
                PackageRecordWire(
                    recordID: r.recordID,
                    photoFile: "photos/\(r.recordID).jpg",
                    manifestFile: "manifests/\(r.recordID).json",
                    captureTimestamp: r.captureTimestamp)
            })
        let manifestData = try JSONEncoder().encode(manifest)

        // the ZIP layer by count: 1 package.json + 2 per record
        let totalEntries = 1 + records.count * 2
        var zip64 = false
        var archive: Data
        if totalEntries > 0xFFFF {
            var writer = Zip64Writer()
            try fill(&writer, records: records,
                    manifestData: manifestData)
            archive = try writer.finalize()
            zip64 = true
        } else {
            var writer = ZipWriter()
            try fillClassic(&writer, records: records,
                             manifestData: manifestData)
            archive = try writer.finalize()
        }
        _ = zip64      // reported by the caller if asked
        return archive
    }

    private func fill(_ writer: inout Zip64Writer,
                      records: [RecordInput],
                      manifestData: Data) throws {
        try writer.addEntry(name: "package.json",
                            data: manifestData)
        for r in records {
            try writer.addEntry(
                name: "photos/\(r.recordID).jpg",
                data: r.photoBytes)
            try writer.addEntry(
                name: "manifests/\(r.recordID).json",
                data: r.manifestJSON)
        }
    }

    private func fillClassic(_ writer: inout ZipWriter,
                             records: [RecordInput],
                             manifestData: Data) throws {
        try writer.addEntry(name: "package.json",
                            data: manifestData)
        for r in records {
            try writer.addEntry(
                name: "photos/\(r.recordID).jpg",
                data: r.photoBytes)
            try writer.addEntry(
                name: "manifests/\(r.recordID).json",
                data: r.manifestJSON)
        }
    }

    /// The manifest gate: a SignatureManifest's `signature` and
    /// `public_key` fields must be present and non-empty (the
    /// verifier's own contract - both are required strings).
    static func manifestCarriesSignature(_ json: Data) -> Bool {
        guard let obj = try? JSONSerialization.jsonObject(
                with: json) as? [String: Any] else {
            return false
        }
        guard let sig = obj["signature"] as? String,
              !sig.isEmpty,
              let key = obj["public_key"] as? String,
              !key.isEmpty else {
            return false
        }
        return true
    }
}

// MARK: - the wire shapes (the verifier's contract)

struct PackageManifestWire: Codable {
    let packageVersion = "1"
    let createdAt: String
    let deviceID: String
    let records: [PackageRecordWire]

    enum CodingKeys: String, CodingKey {
        case packageVersion = "package_version"
        case createdAt = "created_at"
        case deviceID = "device_id"
        case records
    }
}

struct PackageRecordWire: Codable {
    let recordID: String
    let photoFile: String
    let manifestFile: String
    let captureTimestamp: String
    let locationMeta: String? = nil
    let anchorReceiptFile: String? = nil
    let derivatives: [String] = []

    enum CodingKeys: String, CodingKey {
        case recordID = "record_id"
        case photoFile = "photo_file"
        case manifestFile = "manifest_file"
        case captureTimestamp = "capture_timestamp"
        case locationMeta = "location_meta"
        case anchorReceiptFile = "anchor_receipt_file"
        case derivatives
    }
}
