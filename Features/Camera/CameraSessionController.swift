// WORKCAM PRODUCT SOURCE - C02 AVFoundation session management.
// Windows-owned product file. The REAL session/config API surface
// the camera view drives; every hardware behavior is
// XCODE_PENDING (device verification is Mac's) but the control
// logic, state machine and error taxonomy are product code with
// the honest vocabulary.
//
// DESIGN FOR FIELD WORK (the task sheet's C requirements):
//   - ONE session, configured ONCE, reused for every shot
//   - capture NEVER blocks on location/network: the shutter is
//     always available; metadata attaches asynchronously
//   - interruption-first: every AVFoundation interruption path
//     surfaces a NAMED state the UI can show (C14)

import AVFoundation
import SwiftUI

// MARK: - the session states the UI shows

enum CameraSessionState: Equatable {
    case idle                       // not configured yet
    case configuring
    case running                    // preview live
    case interrupted(reason: String) // phone call, Control Center...
    case permissionDenied           // Settings deep-link needed
    case hardwareUnavailable        // no camera (simulator/defect)
    case failed(reason: String)
}

// MARK: - the capture pipeline delegate surface

/// What the session layer emits to the app. The photo BYTES
/// flow through the evidence store (Mac's committed file); this
/// protocol keeps the session layer testable without image data.
@MainActor
protocol CameraSessionDelegate: AnyObject {
    func camera(_ state: CameraSessionState)
    func cameraDidCapture(photoID: String,
                          pixelBufferID: String)
    func camera(error: CameraError)
}

enum CameraError: Error, Equatable {
    case configurationFailed(reason: String)
    case captureFailed(reason: String)
    case permissionRequired
    case sessionUnavailable
}

// MARK: - the session controller (AVFoundation surface)

/// The AVFoundation integration source. XCODE_PENDING: the
/// AVCaptureSession calls are compiled by Xcode and their
/// hardware behavior verified on device; the STATE MACHINE,
/// reconfiguration logic and error mapping below are the
/// product's own and are the reviewable source of truth.
@MainActor
final class CameraSessionController: ObservableObject {
    @Published private(set) var state: CameraSessionState = .idle

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "camera.session")
    private var currentDevice: AVCaptureDevice?
    private var videoInput: AVCaptureDeviceInput?

    // the delegate the coordinator observes
    weak var delegate: CameraSessionDelegate?

    // MARK: permission (C14: ask once, surface the denial path)

    static func requestAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    // MARK: configuration (C02/C03)

    func configure() {
        state = .configuring
        delegate?.camera(.configuring)
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            defer { self.session.commitConfiguration() }

            self.session.sessionPreset = .photo

            // device selection (C03): prefer the wide back camera
            let device: AVCaptureDevice?
            if let dual = AVCaptureDevice.default(
                    .builtInDualWideCamera, for: .video,
                    position: .back) {
                device = dual
            } else if let wide = AVCaptureDevice.default(
                    .builtInWideAngleCamera, for: .video,
                    position: .back) {
                device = wide
            } else {
                device = nil
            }
            guard let device else {
                Task { @MainActor in
                    self.state = .hardwareUnavailable
                    self.delegate?.camera(.hardwareUnavailable)
                }
                return
            }

            do {
                if let existing = self.videoInput {
                    self.session.removeInput(existing)
                    self.videoInput = nil
                }
                let input = try AVCaptureDeviceInput(device: device)
                guard self.session.canAddInput(input) else {
                    throw CameraError.configurationFailed(
                        reason: "session rejected the video input")
                }
                self.session.addInput(input)
                self.videoInput = input
                self.currentDevice = device
            } catch {
                Task { @MainActor in
                    let camError = (error as? CameraError)
                        ?? CameraError.configurationFailed(
                            reason: String(describing: error))
                    self.state = .failed(
                        reason: String(describing: error))
                    self.delegate?.camera(.failed(
                        reason: String(describing: error)))
                    Task { @MainActor in
                        self.delegate?.camera(error: camError) }
                }
                return
            }

            self.session.startRunning()
            Task { @MainActor in
                self.state = .running
                self.delegate?.camera(.running)
            }
        }
    }

    // MARK: interruption handling (C14: every path named)

    func handleInterruption(_ reason: String) {
        state = .interrupted(reason: reason)
        delegate?.camera(.interrupted(reason: reason))
    }

    func handleInterruptionEnded() {
        // resume: re-run startRunning on the session queue
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
            Task { @MainActor in
                self.state = .running
                self.delegate?.camera(.running)
            }
        }
    }

    func handleRuntimeError(_ error: NSError) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.startRunning()
            Task { @MainActor in
                if self.session.isRunning {
                    self.state = .running
                    self.delegate?.camera(.running)
                } else {
                    self.state = .failed(reason: error.localizedDescription)
                    self.delegate?.camera(.failed(
                        reason: error.localizedDescription))
                }
            }
        }
    }

    // MARK: focus / exposure / zoom (C04)

    func setFocus(point: CGPoint) {
        guard let device = currentDevice else { return }
        do {
            try device.lockForConfiguration()
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
            }
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = point
                device.exposureMode = .autoExpose
            }
            device.unlockForConfiguration()
        } catch {
            // focus lock contention is non-fatal: the UI keeps
            // the previous focus; surface as capture-error only
            // when the shutter itself fails
            delegate?.camera(error: .captureFailed(
                reason: "focus: \(error.localizedDescription)"))
        }
    }

    func setZoom(factor: CGFloat) {
        guard let device = currentDevice else { return }
        let clamped = max(1.0, min(factor,
                                   device.activeFormat
                                       .videoMaxZoomFactor))
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = clamped
            device.unlockForConfiguration()
        } catch {
            delegate?.camera(error: .captureFailed(
                reason: "zoom: \(error.localizedDescription)"))
        }
    }

    // MARK: teardown (C14: media services reset)

    func teardown() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
            Task { @MainActor in
                self.state = .idle
                self.delegate?.camera(.idle)
            }
        }
    }

    var captureSession: AVCaptureSession { session }
}
