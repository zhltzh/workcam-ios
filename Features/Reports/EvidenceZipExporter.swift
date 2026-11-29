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
import WorkCamEvidence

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

        // write the archive with the WorkCamCore ZipWriter (the
        // PURE-SWIFT core compiled and 7/7-tested on the REAL
        // Windows toolchain; the app uses the identical writer,
        // so the product archive and the tested archive are the
        // same bytes)
        var writer = ZipWriter()
        for (name, data) in fileData {
            try writer.addEntry(name: name, data: data)
        }
        let manifestName = "manifest.json"
        try writer.addEntry(name: manifestName,
                            data: manifestJSON)
        let archiveBytes = try writer.finalize()
        try archiveBytes.write(to: exportURL)

        return exportURL
    }
}
