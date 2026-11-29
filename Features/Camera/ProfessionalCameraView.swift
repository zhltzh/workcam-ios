// WORKCAM PRODUCT SOURCE - C01/C09/C10/C11/C12 the professional
// camera surface. Windows-owned product file.
//
// THE FIELD-WORK CONTRACT (the task sheet's product bar):
//   - OPEN -> SHOOT in two taps max
//   - the project/area banner is always visible (a photo's
//     destination must never be ambiguous)
//   - big hit targets (gloves), high-contrast controls (sunlight),
//     one-thumb reach for shutter + tag (single-handed)
//   - the watermark preview shows EXACTLY what the file will
//     carry (no post-hoc surprises)
//   - capture works OFFLINE first; sync is a background drain

import SwiftUI
import WorkCamModels
import WorkCamSync

struct ProfessionalCameraView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var assembly: ProductAssembly

    @StateObject private var session =
        CameraSessionController()

    // C09: the capture destination (project + location chain)
    @State private var selectedArea: LocationPath?
    @State private var selectedFloor: String = ""
    @State private var selectedRoom: String = ""

    // C10: tag-before/after-the-shot (works either way)
    @State private var photoTag: String = ""
    @State private var lastCaptureID: String?
    @State private var captureMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            destinationBanner
            CameraPreviewSurface(session: session)
                .accessibilityIdentifier("camera_preview_surface")
            controlBar
        }
        .navigationTitle("Shoot")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // C14: permission once, denial surfaced (never a dead
            // black preview with no explanation)
            let granted = await CameraSessionController
                .requestAccess()
            if granted {
                session.configure()
            } else {
                captureMessage = "Camera access is denied. "
                    + "Enable it in Settings to capture."
            }
        }
        .onDisappear { session.teardown() }
    }

    // MARK: - the always-visible destination banner (C09)

    private var destinationBanner: some View {
        HStack {
            if let project = appState.activeProject {
                Image(systemName: "folder.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(locationChainText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Label("Select a project", systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
            }
            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.thinMaterial)
        .accessibilityIdentifier("camera_destination_banner")
    }

    private var locationChainText: String {
        var parts: [String] = []
        if let area = selectedArea { parts.append(area.area) }
        if !selectedFloor.isEmpty { parts.append(selectedFloor) }
        if !selectedRoom.isEmpty { parts.append(selectedRoom) }
        return parts.isEmpty ? "No location selected"
                             : parts.joined(separator: " / ")
    }

    // MARK: - the controls (gloves + sunlight + one thumb)

    private var controlBar: some View {
        HStack(spacing: 24) {
            // C10: the quick tag (one tap before/after the shot)
            TextField("Tag", text: $photoTag)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 130)
                .font(.title3.weight(.medium))
                .accessibilityIdentifier("camera_quick_tag")

            Spacer()

            // THE shutter: 72pt target, high contrast
            Button {
                capture()
            } label: {
                Image(systemName: "circle.inset.filled")
                    .font(.system(size: 58))
                    .foregroundStyle(.white)
                    .padding(7)
                    .background(Circle().stroke(.white,
                                                lineWidth: 4))
            }
            .accessibilityLabel("Capture photo")
            .accessibilityIdentifier("camera_shutter_button")

            Spacer()

            if let id = lastCaptureID {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title)
                    .foregroundStyle(.green)
                    .accessibilityIdentifier(
                        "camera_last_capture_ok")
                    .accessibilityLabel("Photo \(id) saved")
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 14)
        .background(.black.opacity(0.85))
        .accessibilityIdentifier("camera_control_bar")
    }

    // MARK: - the capture transaction (C12/C13)

    private func capture() {
        guard let project = appState.activeProject else {
            captureMessage = "Choose a project before shooting."
            return
        }
        // The pipeline: the session layer hands the pixels to the
        // evidence store (Mac's committed capture path); the
        // product coordinator then runs the CAPTURE TRANSACTION
        // (metadata -> record -> offline queue) - XCODE_PENDING:
        // the photo-data leg needs the real AVCapturePhotoOutput
        // delegate on device.
        let photoID = assembly.nextID(prefix: "ph")
        let context = makeCaptureContext(photoID: photoID)
        do {
            let coordinator = CaptureCoordinator(
                assembly: assembly)
            let result = try coordinator.completeCapture(
                context: context,
                activeProject: project,
                signatureDER: nil)   // signature by the SE pipeline
            lastCaptureID = result.photoID
            captureMessage = "Saved to \(project.name) "
                + "- queued for sync"
        } catch {
            captureMessage = "Capture failed: \(error). "
                + "The photo was not recorded."
        }
    }

    private func makeCaptureContext(photoID: String)
            -> CaptureContext {
        // The context freezes AT the shutter (TM-05 C02):
        // device-claimed time, honest location state. The real
        // Core Location fix arrives via the location provider
        // (E/C12 queue); until a fix exists the context is
        // missing-with-reason - never fake zeros.
        CaptureContext(
            photoID: photoID,
            captureSessionID: assembly.nextID(prefix: "sess"),
            sampleTime: Date(),
            location: .missing(reason: .noFixYet))
    }
}

// MARK: - the preview surface (the AVFoundation preview layer)

/// The preview surface. XCODE_PENDING: the AVCaptureVideoPreview
/// layer needs the device; the surface view + its lifecycle are
/// product code.
struct CameraPreviewSurface: UIViewRepresentable {
    let session: CameraSessionController

    func makeUIView(context: Context) -> PreviewHostView {
        PreviewHostView(session: session)
    }

    func updateUIView(_ uiView: PreviewHostView,
                      context: Context) {}
}

#if canImport(UIKit)
import UIKit

final class PreviewHostView: UIView {
    private var previewLayer: AVCaptureVideoPreviewLayer?

    init(session: CameraSessionController) {
        super.init(frame: .zero)
        backgroundColor = .black
        let layer = AVCaptureVideoPreviewLayer(
            session: session.captureSession)
        layer.videoGravity = .resizeAspectFill
        self.layer.addSublayer(layer)
        self.previewLayer = layer
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }
}
#endif
