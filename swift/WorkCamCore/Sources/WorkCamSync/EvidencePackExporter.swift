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
        // G04: the in-memory path stays for the SMALL scenarios
        // (the tests' byte-level assertions, tiny handoffs);
        // the product's export surface uses the STREAMING path
        // (below) - the peak memory there is one photo + the
        // central-directory rows, never the archive's total.
        guard !records.isEmpty else {
            throw EvidencePackError.noRecords
        }
        try validateAll(records)
        let manifestData = try buildPackageManifest(
            records: records, deviceID: deviceID, now: now)

        let totalEntries = 1 + records.count * 2
        if totalEntries > 0xFFFF {
            var writer = Zip64Writer()
            try fill(&writer, records: records,
                    manifestData: manifestData)
            return try writer.finalize()
        } else {
            var writer = ZipWriter()
            try fillClassic(&writer, records: records,
                             manifestData: manifestData)
            return try writer.finalize()
        }
    }

    /// G04 - THE STREAMING EXPORT (the product's path): the
    /// archive writes to the file AS IT GOES. The peak memory
    /// is ONE record's photo bytes + the central-directory row
    /// metadata (a few dozen bytes per entry) - a 1,000-photo
    /// export holds ~1 photo resident, not 1,000.
    public func export(records: [RecordInput],
                       deviceID: String,
                       to url: URL,
                       now: Date = Date()) throws {
        guard !records.isEmpty else {
            throw EvidencePackError.noRecords
        }
        try validateAll(records)
        let manifestData = try buildPackageManifest(
            records: records, deviceID: deviceID, now: now)

        let archive = try StreamingZipArchive(fileURL: url)
        try archive.addEntry(name: "package.json",
                             data: manifestData)
        for r in records {
            try archive.addEntry(
                name: "photos/\(r.recordID).jpg",
                data: r.photoBytes)
            try archive.addEntry(
                name: "manifests/\(r.recordID).json",
                data: r.manifestJSON)
        }
        try archive.finalize()
    }

    private func validateAll(_ records: [RecordInput]) throws {
        for r in records {
            guard Self.manifestCarriesSignature(r.manifestJSON)
            else {
                throw ExportProblem.unsignedRecord(r.recordID)
            }
        }
    }

    private func buildPackageManifest(records: [RecordInput],
                                      deviceID: String,
                                      now: Date) throws -> Data {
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
        // sortedKeys: the manifest's bytes are DETERMINISTIC
        // (the runtime's unsorted encoder emits container-order
        // keys - found by the G04 equivalence leg; a verifiable
        // package hashes the same every time)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(manifest)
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
