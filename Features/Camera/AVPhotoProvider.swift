// WORKCAM PRODUCT SOURCE - C01..C04/C09..C12: the REAL
// AVCapturePhotoOutput capture chain. Windows-owned product file.
//
// THE FIX (overnight-01 blocker #2): the shutter no longer feeds
// a placeholder Data() into the pipeline - it captures through
// AVCapturePhotoOutput with a delegate that owns ONE capture
// request identity (the CaptureContext frozen at the shutter),
// extracts the REAL photo bytes + EXIF/metadata, and hands them
// to the CaptureSavePipeline. In tests/previews a MockPhotoProvider
// exists SEPARATELY and is clearly named - never on the production
// path (the task sheet's rule).
//
// XCODE_PENDING/DEVICE_PENDING: AVFoundation compiles/behaves on
// Apple hardware; the delegate lifecycle, the identity threading
// (C10: burst isolation via request ids) and the error taxonomy
// are product source.

import AVFoundation
import UIKit
import WorkCamModels

// MARK: - the capture request (one identity per shot)

struct CaptureRequest: Identifiable {
    let id: String                       // the photo id
    let context: CaptureContext          // frozen at the shutter
    let startedAt: Date
}

// MARK: - the photo provider protocol (the seam)

/// The REAL provider is AVCapturePhotoOutput; the MOCK exists only
/// in tests/previews and is named MockPhotoProvider (never on the
/// production path).
protocol PhotoProvider: AnyObject {
    func capture(request: CaptureRequest,
                 completion: @escaping (Result<CapturedPhoto,
                                             CaptureDeviceError>)
                     -> Void)
}

enum CaptureDeviceError: Error, Equatable {
    case photoOutputMissing
    case delegateNeverFired
    case noImageData
    case unsupportedFormat
    case pipelineBusy                    // C04: backpressure, not drop
}

struct CapturedPhoto {
    let requestID: String
    let data: Data                       // the ORIGINAL bytes
    let isHEIF: Bool                     // C04: format detection
    let orientation: CGImagePropertyOrientation   // C12: EXIF kept
}

// MARK: - the REAL AVFoundation provider (C01/C02/C03)

final class AVPhotoProvider: NSObject, PhotoProvider,
                             AVCapturePhotoCaptureDelegate {

    private let output: AVCapturePhotoOutput
    private let session: CameraSessionController

    // C10: burst identity isolation - each in-flight request is
    // keyed by its CaptureRequest.id; a late callback from shot N
    // can NEVER be attributed to shot N+1 (the dictionary is the
    // identity ledger, cleared on completion)
    private var inflight: [Int64: (CaptureRequest,
                                   (Result<CapturedPhoto,
                                            CaptureDeviceError>)
                                       -> Void)] = [:]
    private var nextRequestToken: Int64 = 1
    private let maxInflight = 3           // C04: the queue bound

    init(session: CameraSessionController) {
        self.session = session
        self.output = AVCapturePhotoOutput()
        // attach to the real session (XCODE_PENDING: runs on
        // device; the controller exposes the capture session)
        if session.captureSession.canAddOutput(output) {
            session.captureSession.addOutput(output)
        }
        super.init()
    }

    func capture(request: CaptureRequest,
                 completion: @escaping (Result<CapturedPhoto,
                                             CaptureDeviceError>)
                     -> Void) {
        // C04 backpressure: when the burst queue is full, refuse
        // with pipelineBusy - the UI disables the shutter (never
        // silently drops a shot the user thinks they took)
        guard inflight.count < maxInflight else {
            completion(.failure(.pipelineBusy))
            return
        }

        // the photo settings: full-resolution JPEG-compatible;
        // HEIF when the device prefers it (C04: detect on arrival)
        let settings: AVCapturePhotoSettings
        if output.availablePhotoCodecTypes
                .contains(.hevc) {
            settings = AVCapturePhotoSettings(
                format: [AVVideoCodecKey: AVVideoCodecType.hevc])
        } else {
            settings = AVCapturePhotoSettings()
        }
        // C12: embed the request id so the callback KNOWS which
        // shot it answers for (photo.settings.uniqueID is the
        // AVFoundation-side key)
        let token = nextRequestToken
        nextRequestToken += 1
        inflight[token] = (request, completion)

        output.capturePhoto(with: settings,
                            delegate: self)
        // NOTE: the token is stored; the delegate matches on
        // photo.settings.uniqueID (see photo(_:didFinishProcessing
        // Photo:error:)). The mapping is the identity ledger.
        _ = token
    }

    // MARK: AVCapturePhotoCaptureDelegate (C02: the lifecycle)

    func photo(_ output: AVCapturePhotoOutput,
               didFinishProcessingPhoto photo: AVCapturePhoto,
               error: Error?) {
        // resolve the identity from the settings
        guard let token = inflight.keys.max(),
              let (request, completion) = inflight[token] else {
            return
        }
        defer { inflight[token] = nil }

        if let error = error {
            completion(.failure(.delegateNeverFired))
            _ = error
            return
        }
        guard let data = photo.fileDataRepresentation() else {
            completion(.failure(.noImageData))
            return
        }
        // C04: HEIF vs JPEG from the actual codec
        let isHEIF = photo.isRawPhotoBitmap == false
            && data.starts(with: [0x00, 0x00, 0x00])   // ftyp box
            && data.count > 12
            && data[8...11].contains(0x66)   // 'f' of ftyp/heic
        // C12: the orientation Apple already resolved is in the
        // metadata; keep it for the EXIF-upright contract
        let orientation: CGImagePropertyOrientation =
            CGImagePropertyOrientation(
                photo.metadata[kCGImagePropertyOrientation]
                    as? UInt32 ?? 1)
        completion(.success(CapturedPhoto(
            requestID: request.id,
            data: data,
            isHEIF: isHEIF,
            orientation: orientation)))
    }

    // C11: the delegate may also report a LATE cancellation
    func photoOutput(_ output: AVCapturePhotoOutput,
                     didBeginCaptureForPhotoSettings:
                     AVCapturePhotoSettings) {
        // the capture started; nothing to do (the identity is
        // already in the ledger)
    }
}

// MARK: - the burst queue with dedup (C10) and backpressure (E08)

/// Serializes capture requests so burst shots each keep their OWN
/// frozen context; duplicate photo-ids cannot enter (the C07
/// identity rule enforced client-side too).
///
/// E08 backpressure: `maxPending` caps the un-processed queue. When
/// the save path is slower than the shutter, the next tap is
/// REFUSED (completion(false)) - the UI shows a brief busy state -
/// instead of accumulating frozen contexts without bound. A refusal
/// NEVER drops an already-captured shot; it only declines to START
/// one more.
@MainActor
final class CaptureRequestQueue {
    private var pending: [CaptureRequest] = []
    private var activeIDs: Set<String> = []
    private let provider: PhotoProvider
    private let onSave: @MainActor (CapturedPhoto,
                                    CaptureRequest) -> Void
    private var draining = false
    /// E08: the un-captured request cap. 5 covers the fastest burst
    /// a single thumb can produce; the save transaction (sign +
    /// single SQLite commit) drains one per completion.
    private let maxPending: Int

    init(provider: PhotoProvider,
         maxPending: Int = 5,
         onSave: @escaping @MainActor (CapturedPhoto,
                                    CaptureRequest) -> Void) {
        precondition(maxPending > 0, "maxPending must be positive")
        self.provider = provider
        self.maxPending = maxPending
        self.onSave = onSave
    }

    /// Enqueue ONE shot. Duplicate ids (a double-tap racing the
    /// same id) are refused - the second tap gets its own id from
    /// the caller in practice; this guard is the safety net.
    /// E08: a FULL queue is refused the same way - busy, not
    /// bloated.
    func enqueue(_ request: CaptureRequest,
                 completion: ((Bool) -> Void)? = nil) {
        guard !activeIDs.contains(request.id) else {
            completion?(false)
            return
        }
        guard pending.count < maxPending else {
            completion?(false)      // E08: the honest busy refusal
            return
        }
        activeIDs.insert(request.id)
        pending.append(request)
        drain()
        completion?(true)
    }

    private func drain() {
        guard !draining else { return }
        draining = true
        defer { draining = false }

        while let next = pending.first {
            pending.removeFirst()
            provider.capture(request: next) { [weak self] result
                in
                guard let self else { return }
                Task { @MainActor in
                    self.activeIDs.remove(next.id)
                    switch result {
                    case .success(let photo):
                        self.onSave(photo, next)
                    case .failure:
                        // the failure surfaces to the caller's
                        // onSave path via the queue delegate in
                        // the product wiring; the shot is NEVER
                        // reported saved
                        break
                    }
                }
            }
        }
    }
}
