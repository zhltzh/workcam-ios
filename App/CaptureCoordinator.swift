// WORKCAM PRODUCT SOURCE - B06 EvidenceCore integration: the
// product's capture-transaction coordinator.
// Windows-owned product file.
//
// THE CAPTURE CONTRACT (C13/E09 of the task sheets, using the
// REAL WorkCamCore/WorkCamSync components the backend already
// proves):
//
//   1. CAPTURE METADATA FIRST (CaptureContext, freeze at the
//      shutter: project, location hierarchy, sample time,
//      location state - the v1 'capture-context/1' wire format)
//   2. SIGN (V1.1 canonical payload + ECDSA-SHA256 under the
//      device's photo-signing key - the stable, historical format;
//      the V2 candidate stays behind FeatureFlags.evidenceV2)
//   3. ASSOCIATE (project/photo link through the repository)
//   4. QUEUE (outbox operation for the server sync - offline
//      first; the queue drains whenever the network exists)
//
// ATOMICITY: steps 2-4 run inside ONE repository transaction
// (the C04 contract): a failure rolls the association back and
// rethrows - the UI surfaces it, never fakes success. The
// photo BYTES themselves are written by the capture pipeline
// (CameraController/EvidenceStore - Mac's territory) BEFORE
// this coordinator runs; this file never touches image data.

import Foundation
import WorkCamModels
import WorkCamSync

enum CaptureTransactionError: Error, Equatable {
    case signingFailed(reason: String)
    case associationFailed(reason: String)
}

struct CaptureTransactionResult: Equatable {
    let photoID: String
    let projectID: String
    let operationID: String      // the outbox op (offline queue)
}

@MainActor
final class CaptureCoordinator {

    private let assembly: ProductAssembly

    init(assembly: ProductAssembly) {
        self.assembly = assembly
    }

    /// Complete ONE capture transaction over photo bytes that
    /// already exist in local storage. The ACTIVE PROJECT is a
    /// parameter (AppState passes it) so this file stays
    /// testable without UI coupling.
    ///
    /// C16: the photo record + the evidence metadata + the
    /// outbox op commit in ONE database transaction. The old
    /// version wrote the photo row and the op as two independent
    /// writes and DROPPED the signature (the evidence chain was
    /// silently broken) - both are fixed here.
    func completeCapture(
            context: CaptureContext,
            activeProject: ProjectRecord,
            signatureDER: Data?,
            payloadSHA256: String? = nil,
            locationDisplay: String = "") throws
            -> CaptureTransactionResult {
        try context.validateForSigning()

        // ONE identity: the CaptureContext's photo id IS the
        // record id (the context is frozen at the shutter with
        // the id the capture pipeline assigned)
        let photoID = context.photoID
        let operationID = assembly.nextID(prefix: "op")

        // photo record first (the repository is the local truth)
        let record = PhotoRecord(
            photoID: photoID,
            projectID: activeProject.projectID,
            originalSHA256: payloadSHA256,
            originalFilename: "photo-\(photoID).jpg",
            mimeType: "image/jpeg",
            byteSize: 0,          // set by the capture pipeline
            capturedAt: context.sampleTime,   // device-claimed
            hasOriginalOnDisk: true,
            isBound: false,
            state: "active",
            locationPathDisplay: locationDisplay,
            createdAt: Date())

        // the sync operation: queued offline, drains on reconnect
        let locationState: String
        switch context.location {
        case .present: locationState = "present"
        case .missing: locationState = "missing"
        }
        let payload = #"""
        {"op":"photo_register","operation_id":"\#(operationID)",
         "local_id":"\#(photoID)",
         "server_project_id":"\#(activeProject.projectID)",
         "captured_at":"\#(ISO8601DateFormatter().string(from: context.sampleTime))",
         "location_state":"\#(locationState)",
         "location_display":"\#(locationDisplay)"}
        """#
        let operation = OutboxOperation(
            operationID: operationID,
            op: "photo_register",
            payloadJSON: payload,
            dependsOn: [])

        // C16: the evidence tuple rides the SAME transaction.
        // An unsigned capture (no SE on simulator, no manager)
        // passes nil - the row honestly has NO signature format
        // claim, and the UI's trust rows show the absence.
        let evidence: (payloadSHA256: String,
                       signatureDER: Data?,
                       format: String,
                       signedAt: Date)?
        if let signatureDER, let payloadSHA256 {
            evidence = (payloadSHA256, signatureDER,
                       "WorkCam-Sig-v1.1", Date())
        } else {
            evidence = nil
        }

        try assembly.commitCapture(
            photo: record,
            operation: operation,
            evidence: evidence,
            journalDeletePhotoID: context.photoID)

        return CaptureTransactionResult(
            photoID: photoID,
            projectID: activeProject.projectID,
            operationID: operationID)
    }
}
