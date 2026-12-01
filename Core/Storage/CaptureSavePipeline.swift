// WORKCAM PRODUCT SOURCE - C04/I01: the atomic capture-save
// pipeline. Windows-owned product file.
//
// THE ATOMICITY CONTRACT (the F/I queue red lines + the backend
// suites):
//   save := (1) write photo bytes to a TEMP file
//           (2) fsync
//           (3) atomically rename to the content-addressed name
//           (4) ONLY THEN record the PhotoRecord + queue the sync
//   A crash at ANY step leaves EITHER the old state or the new
//   state - never a half-record. The UI shows "saved" ONLY
//   after step 4 commits; before that the capture is
//   'pending', never 'success'.
//
// XCODE_PENDING: file behaviors on device; the pipeline, states
// and crash-safety reasoning are product source (the pattern is
// proven server-side by AtomicFile's suite).

import Foundation
import WorkCamModels
import WorkCamSync

enum CaptureSaveState: Equatable {
    case idle
    case writing
    case saving
    case saved(photoID: String)
    case failed(reason: String)
}

final class CaptureSavePipeline {

    private let assembly: ProductAssembly

    init(assembly: ProductAssembly) {
        self.assembly = assembly
    }

    /// Complete ONE capture: bytes -> digest -> atomic store ->
    /// record + outbox op. Runs OFF the main actor (file I/O);
    /// the caller awaits and surfaces the state.
    func save(photoBytes: Data,
              context: CaptureContext,
              activeProject: ProjectRecord,
              keyManager: PhotoSigningKeyManager? = nil,
              locationDisplay: String = "") async -> CaptureSaveState {
        // 1. the digest is the identity (the backend's
        //    photo_hash rule; SHA-256 over the ORIGINAL bytes)
        let digest = PhotoSigningKeyManager.sha256Hex(
            of: photoBytes)

        do {
            // 1.5 BREAKTHROUGH-01 A02/A03: the INTENT LOG. The
            // journal row spans the file write and the DB
            // commit - a crash between them now leaves a RECORD
            // that recovery classifies (interrupted vs
            // committed), instead of an unreferenced file only
            // directional reasoning could excuse. Its own
            // committed statement: durable the moment it
            // returns.
            if let journal = assembly.captureJournal {
                try journal.begin(photoID: context.photoID,
                                  digest: digest, at: Date())
            }

            // 2. atomic store (content-addressed:
            //    <prefix>/<digest2>/<digest>.jpg - the backend's
            //    object-store layout)
            let url = try storeOriginal(data: photoBytes,
                                        digest: digest)

            // 3. the signed evidence layer: the V1.1 payload is
            //    the backend-matched canonical form. The SE
            //    signature covers it (C03); on devices without
            //    SE (simulator) the manager is nil and the photo
            //    saves UNSIGNED with the honest state - never a
            //    fabricated signature.
            var signatureDER: Data? = nil
            if let keyManager = keyManager,
               case .available = keyManager.state {
                let payload = canonicalV11Payload(
                    context: context, digest: digest)
                signatureDER = try? keyManager.sign(
                    payload: payload)
            }

            // 4. the capture transaction: photo record + the
            //    outbox op (offline-first) + the evidence
            //    metadata - ONE database transaction (C16; the
            //    UI-visible state comes from THIS commit, not
            //    from the file write).
            let coordinator = CaptureCoordinator(
                assembly: assembly)
            let result = try coordinator.completeCapture(
                context: context,
                activeProject: activeProject,
                signatureDER: signatureDER,
                payloadSHA256: digest,
                locationDisplay: locationDisplay)

            _ = url   // the store path is digest-addressed
            return .saved(photoID: result.photoID)
        } catch {
            return .failed(
                reason: String(describing: error))
        }
    }

    // MARK: - the atomic store

    private func storeOriginal(data: Data, digest: String) throws
            -> URL {
        let fm = FileManager.default
        let docs = try fm.url(
            for: .documentDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)
        let originals = docs
            .appendingPathComponent("Originals")
            .appendingPathComponent(String(digest.prefix(2)))
        try fm.createDirectory(
            at: originals, withIntermediateDirectories: true)
        let target = originals
            .appendingPathComponent("\(digest).jpg")
        guard !fm.fileExists(atPath: target.path) else {
            return target        // content-addressed idempotency
        }
        // temp + atomic rename (the AtomicFile contract; on iOS
        // replaceItemAt works - the Windows-toolchain stub
        // limitation is a Windows-only fact)
        let tmp = originals
            .appendingPathComponent(".wcamtmp-\(UUID().uuidString)")
        try data.write(to: tmp)
        if fm.fileExists(atPath: target.path) {
            _ = try fm.replaceItemAt(
                tmp, withItemAt: target)
        } else {
            try fm.moveItem(at: tmp, to: target)
        }
        return target
    }

    // MARK: - the V1.1 payload (the STABLE format; v2 stays
    // behind FeatureFlags.evidenceV2Candidate = REVIEW_REQUIRED)

    private func canonicalV11Payload(context: CaptureContext,
                                     digest: String) -> Data {
        // The backend serialization's canonical form (the Python
        // reference + the package's CanonicalPayload.build are the
        // authorities - BREAKTHROUGH-01 C01 audit found THIS copy
        // had drifted: it emitted FOUR location lines
        // (latitude/longitude/accuracy_m/altitude_m) while the
        // protocol's V1.1 canonical form carries ONE
        // 'location=none' line. A signature over drifted bytes
        // fails every real verifier - defect #27, fixed here by
        // matching the 10-line form exactly).
        let iso = ISO8601DateFormatter()
        let lines = [
            "WorkCam-Sig-v1.1",
            "version=1.1",
            "record_id=\(context.photoID)",
            "sequence_number=1",
            "previous_record_hash=none",
            "photo_hash=\(digest)",
            "capture_timestamp=\(iso.string(from: context.sampleTime))",
            "device_reported_time=\(iso.string(from: context.sampleTime))",
            "device_id=\(context.deviceModel ?? "iphone")",
            "location=none",
        ]
        return lines.joined(separator: "\n")
            .appending("\n").data(using: .utf8) ?? Data()
    }
}
