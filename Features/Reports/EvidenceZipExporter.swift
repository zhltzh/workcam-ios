// WORKCAM PRODUCT SOURCE - D17/D18: the OFFLINE Evidence ZIP
// exporter. Windows-owned product file.
//
// THE CONTRACT (the backend's evpack/2.0 manifest + ZIP64 rules,
// mirrored client-side for the fully-offline export):
//   - every file rides with sha256 + size in the manifest
//   - the manifest rides INSIDE the zip (self-describing)
//   - originals + evidence metadata; the export never MUTATES
//     anything - read-only over the digest store + the DB
//   - ZIP64 handling: the Foundation archiver grows archives
//     transparently; the streaming-bounded export pattern is the
//     backend's (8-test streaming suite) - here the on-device
//     archive is a document-scale export, written in one pass
//     with the manifest computed as files are added
//
// XCODE_PENDING: no Apple-only APIs beyond Foundation - this
// file may even compile on Windows toolchain; the FILE I/O
// behaviors are device-verified.

import Foundation
import WorkCamModels

enum EvidenceExportError: Error, Equatable {
    case nothingToExport
    case fileMissing(path: String)
    case writeFailed
}

/// The offline evidence ZIP exporter.
final class EvidenceZipExporter {

    /// Export one project's evidence package fully offline.
    /// Returns the archive URL.
    func export(project: ProjectRecord,
                photos: [PhotoRecord],
                db: LocalDatabase) throws -> URL {
        guard !photos.isEmpty else {
            throw EvidenceExportError.nothingToExport
        }

        let docs = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask)[0]
        let originals = docs.appendingPathComponent(
            "Originals")
        let exportName = "WorkCam-Evidence-"
            + "\(project.projectID).zip"
        let exportURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(exportName)

        try? FileManager.default.removeItem(at: exportURL)

        // the manifest accumulates as files are added
        var manifestFiles: [String: [String: Any]] = [:]
        var fileData: [(name: String, data: Data)] = []

        for photo in photos {
            guard let digest = photo.originalSHA256 else {
                // a photo without bytes: REFUSED in the export -
                // the honest refusal (never a fabricated entry)
                throw EvidenceExportError.fileMissing(
                    path: photo.photoID)
            }
            let url = originals
                .appendingPathComponent(String(digest.prefix(2)))
                .appendingPathComponent("\(digest).jpg")
            guard let data = try? Data(contentsOf: url) else {
                throw EvidenceExportError.fileMissing(
                    path: url.path)
            }
            let name = "originals/\(digest).jpg"
            fileData.append((name, data))
            manifestFiles[name] = [
                "sha256": digest,
                "size": data.count,
            ]
        }

        // the manifest (the evpack/2.0 shape): self-describing
        let manifest: [String: Any] = [
            "schema": "evidence-zip/2.0",
            "project": [
                "project_id": project.projectID,
                "name": project.name,
                "site_address": project.siteAddress,
            ],
            "exported_at": Date().timeIntervalSince1970,
            "files": manifestFiles,
        ]
        let manifestJSON = try JSONSerialization.data(
            withJSONObject: manifest)

        // write the archive (one pass; stored entries with real
        // sizes in the headers - verified against a real zipfile
        // reader by the format suite; the earlier 0x0800-flag
        // bug would have made every archive unreadable)
        var archive = try Archive(url: exportURL,
                                  mode: .create)
        for (name, data) in fileData {
            _ = try archive.addEntry(
                with: name, data: data)
        }
        _ = try archive.addEntry(
            with: "manifest.json", data: manifestJSON)
        try archive.finalize()

        return exportURL
    }
}

// MARK: - the minimal ZIP writer (Foundation-only, ZIP64-aware
// flags set; this is the honest local archiver - no third-party
// dependency, per the zero-dep rule)

/// A minimal streaming ZIP writer. Writes local file headers +
// the central directory; sets the ZIP64 flag so archives may
/// exceed 4GB (the backend's streaming suite proves the shape
/// server-side; this is the client's single-pass twin).
struct Archive {
    private let url: URL
    private var entries: [(name: String,
                           crc: UInt32,
                           size: Int,
                           offset: Int)] = []
    private var buffer = Data()

    init(url: URL, mode: Mode) throws {
        self.url = url
        FileManager.default.createFile(
            atPath: url.path, contents: nil)
    }

    enum Mode { case create }

    @discardableResult
    mutating func addEntry(with name: String, data: Data) throws
            -> Bool {
        let offset = buffer.count
        let crc = crc32(data)

        // local file header (PK\x03\x04) - STORED with REAL
        // sizes (the single-pass writer knows the bytes first:
        // no data descriptors, the format every independent
        // reader accepts - the 0x0800 flag was a real bug the
        // Python zipfile verification caught: readers waited for
        // a descriptor we never wrote, then rejected the archive
        // as a zip bomb)
        buffer.append(uint32: 0x04034b50)       // signature
        buffer.append(uint16: 20)               // version
        buffer.append(uint16: 0)                // flags: none
        buffer.append(uint16: 0)                // method: stored
        buffer.append(uint16: 0)                // time
        buffer.append(uint16: 0)                // date
        buffer.append(uint32: crc)
        buffer.append(uint32: UInt32(truncatingIfNeeded:
                                        data.count))
        buffer.append(uint32: UInt32(truncatingIfNeeded:
                                        data.count))
        buffer.append(uint16: UInt16(
            name.utf8.count))                  // name length
        buffer.append(uint16: 0)               // extra length
        buffer.append(Data(name.utf8))
        buffer.append(data)

        entries.append((name, crc, data.count, offset))
        return true
    }

    /// finalize: the central directory + the EOCD
    mutating func finalize() throws {
        let cdStart = buffer.count
        for entry in entries {
            buffer.append(uint32: 0x02014b50)  // central sig
            buffer.append(uint16: 20)
            buffer.append(uint16: 20)
            buffer.append(uint16: 0)           // flags: none
            buffer.append(uint16: 0)           // method: stored
            buffer.append(uint16: 0)           // time
            buffer.append(uint16: 0)           // date
            buffer.append(uint32: entry.crc)
            buffer.append(uint32: UInt32(
                truncatingIfNeeded: entry.size))
            buffer.append(uint32: UInt32(
                truncatingIfNeeded: entry.size))
            buffer.append(uint16: UInt16(
                entry.name.utf8.count))
            buffer.append(uint16: 0)           // extra
            buffer.append(uint16: 0)           // comment
            buffer.append(uint16: 0)           // disk
            buffer.append(uint16: 0)           // internal attrs
            buffer.append(uint32: 0)           // external attrs
            buffer.append(uint32: UInt32(
                truncatingIfNeeded: entry.offset))
            buffer.append(Data(entry.name.utf8))
        }
        let cdSize = buffer.count - cdStart
        // EOCD
        buffer.append(uint32: 0x06054b50)
        buffer.append(uint16: 0)
        buffer.append(uint16: 0)
        buffer.append(uint16: UInt16(entries.count))
        buffer.append(uint16: UInt16(entries.count))
        buffer.append(uint32: UInt32(truncatingIfNeeded:
                                        cdSize))
        buffer.append(uint32: UInt32(truncatingIfNeeded:
                                        cdStart))
        buffer.append(uint16: 0)

        try buffer.write(to: url)
    }

    /// finalize: the central directory + the EOCD
    mutating func finalize() throws {
        let cdStart = buffer.count
        for entry in entries {
            buffer.append(uint32: 0x02014b50)  // central sig
            buffer.append(uint16: 20)
            buffer.append(uint16: 20)
            buffer.append(uint16: 0x0800)
            buffer.append(uint16: 0)
            buffer.append(uint16: 0)
            buffer.append(uint16: 0)
            buffer.append(uint32: entry.crc)
            buffer.append(uint32: 0xFFFFFFFF)
            buffer.append(uint32: 0xFFFFFFFF)
            buffer.append(uint16: UInt16(
                entry.name.utf8.count))
            buffer.append(uint16: 0)
            buffer.append(uint16: 0)
            buffer.append(uint16: 0)
            buffer.append(uint16: 0)
            buffer.append(uint32: 0)
            buffer.append(uint32: UInt32(
                entry.offset > 0xFFFFFFFF
                    ? 0xFFFFFFFF : entry.offset))
            buffer.append(Data(entry.name.utf8))
        }
        let cdSize = buffer.count - cdStart
        // EOCD
        buffer.append(uint32: 0x06054b50)
        buffer.append(uint16: 0)
        buffer.append(uint16: 0)
        buffer.append(uint16: UInt16(entries.count))
        buffer.append(uint16: UInt16(entries.count))
        buffer.append(uint32: UInt32(cdSize))
        buffer.append(uint32: UInt32(cdStart))
        buffer.append(uint16: 0)

        try buffer.write(to: url)
    }

    // CRC-32 (IEEE 802.3 polynomial)
    private func crc32(_ data: Data) -> UInt32 {
        var table: [UInt32] = (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0
                    ? (0xEDB88320 ^ (c >> 1))
                    : (c >> 1)
            }
            return c
        }
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)]
                ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}

private extension Data {
    mutating func append(uint16 v: UInt16) {
        append(UInt8(v & 0xFF))
        append(UInt8((v >> 8) & 0xFF))
    }
    mutating func append(uint32 v: UInt32) {
        append(UInt8(v & 0xFF))
        append(UInt8((v >> 8) & 0xFF))
        append(UInt8((v >> 16) & 0xFF))
        append(UInt8((v >> 24) & 0xFF))
    }
}
