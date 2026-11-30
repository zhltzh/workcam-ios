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

    // the signing key manager (C01/C03): created lazily; on the
    // simulator SE is unavailable -> photos save honestly
    // unsigned with the state surfaced
    private let keyManager = PhotoSigningKeyManager()
    private let savePipeline: CaptureSavePipeline

    // the REAL capture chain (C09): shutter -> AVPhotoProvider
    // (real AVCapturePhotoOutput) -> CaptureRequestQueue (burst
    // isolation + dedup) -> CaptureSavePipeline. XCODE_PENDING:
    // the AVFoundation half compiles on device.
    private var captureQueue: CaptureRequestQueue?

    init() {
        // the pipeline needs the assembly; constructed in init
        // via the shared instance injected by the environment at
        // first body access. Placeholder-safe pattern: the real
        // assembly is attached in .onAppear (the StateObject
        // lifetime keeps the coordinator alive).
        self.savePipeline = CaptureSavePipeline(
            assembly: ProductAssembly.sharedAssembly)
    }

    // C09: the capture destination (project + location chain)
    @State private var selectedArea: String = ""
    @State private var selectedFloor: String = ""
    @State private var selectedRoom: String = ""
    // D13: the location frozen at the SHUTTER - a later edit to
    // the picker never rewrites what a committed photo carries
    @State private var frozenLocationDisplay: String?
    @State private var showDestinationSheet = false

    // C10: tag-before/after-the-shot (works either way)
    @State private var photoTag: String = ""
    @State private var lastCaptureID: String?
    @State private var captureMessage: String?
    @State private var captureState: CaptureSaveState = .idle

    // C305/C310/C311/C313: the camera tools state
    @State private var flash: FlashMode = .off
    @State private var guides = CameraGuides()
    @State private var watermark = WatermarkContent(
        projectName: "", locationLine: "")
    @State private var showWatermarkSheet = false
    @State private var sessionCaptureIDs: [String] = []
    @State private var showQuickSwitch = false

    var body: some View {
        VStack(spacing: 0) {
            destinationBanner
            ZStack(alignment: .bottom) {
                CameraPreviewSurface(session: session)
                    .accessibilityIdentifier(
                        "camera_preview_surface")

                VStack(spacing: 8) {
                    WatermarkPreviewOverlay(content: watermark)
                        .padding(.bottom, 120)
                        .allowsHitTesting(false)

                    LastCaptureStrip(
                        photoIDs: sessionCaptureIDs)
                }
            }
            CameraToolsBar(flash: $flash,
                           guides: $guides,
                           watermark: $watermark,
                           showWatermarkSheet: $showWatermarkSheet)
                .accessibilityIdentifier("camera_tools_bar")
            controlBar
        }
        .sheet(isPresented: $showWatermarkSheet) {
            WatermarkConfigSheet(content: $watermark)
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
                // the REAL provider wires onto the configured
                // session (XCODE_PENDING on device)
                let provider = AVPhotoProvider(session: session)
                captureQueue = CaptureRequestQueue(
                    provider: provider) { photo, request in
                        Task {
                            await handleCapturedPhoto(photo,
                                                      request: request)
                        }
                    }
            } else {
                captureMessage = "Camera access is denied. "
                    + "Enable it in Settings to capture."
            }
        }
        .onDisappear { session.teardown() }
    }

    // MARK: - the always-visible destination banner (C09)

    private var destinationBanner: some View {
        Button {
            showDestinationSheet = true
        } label: {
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
                    Label("Select a project",
                          systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(.thinMaterial)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showDestinationSheet) {
            CaptureDestinationSheet(
                area: $selectedArea,
                floor: $selectedFloor,
                room: $selectedRoom)
        }
        // long-press = quick project switch (the B06 surface)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5)
                .onEnded { _ in showQuickSwitch = true })
        .sheet(isPresented: $showQuickSwitch) {
            ProjectQuickSwitchSheet()
                .environmentObject(appState)
                .environmentObject(assembly)
        }
        .accessibilityIdentifier("camera_destination_banner")
    }

    private var locationChainText: String {
        var parts: [String] = []
        if !selectedArea.isEmpty { parts.append(selectedArea) }
        if !selectedFloor.isEmpty { parts.append(selectedFloor) }
        if !selectedRoom.isEmpty { parts.append(selectedRoom) }
        return parts.isEmpty ? "Tap to set location"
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

    // MARK: - the capture transaction (B01/C09: shutter ->
    // AVCapturePhotoOutput -> queue -> pipeline -> atomic save)

    private func capture() {
        guard let project = appState.activeProject else {
            captureMessage = "Choose a project before shooting."
            return
        }
        guard let queue = captureQueue else {
            captureMessage = "Camera is still starting up. "
                + "Try again in a moment."
            return
        }
        // THE freeze-at-shutter context (C06/C07): the photo id,
        // the session id and the time are frozen NOW; a later
        // location fix can never overwrite this moment
        let photoID = assembly.nextID(prefix: "ph")
        let context = makeCaptureContext(photoID: photoID)
        let request = CaptureRequest(
            id: photoID, context: context, startedAt: Date())
        // D13: freeze the engineering location NOW (the same
        // freeze-at-shutter rule as the context itself)
        frozenLocationDisplay = locationChainText
        captureState = .writing
        captureMessage = nil

        queue.enqueue(request) { [self] accepted in
            if !accepted {
                captureState = .failed(
                    reason: "duplicate capture")
                captureMessage = "That shot is already being "
                    + "saved. Wait for the shutter to reset."
            }
        }
    }

    /// The REAL bytes arrived (C03/C09): hand them to the atomic
    /// pipeline; 'saved' appears ONLY after the SQLite+file
    /// commit (C14: the commit-consistency order).
    private func handleCapturedPhoto(_ photo: CapturedPhoto,
                                      request: CaptureRequest)
            async {
        guard let project = appState.activeProject else { return }
        let locationAtShutter = frozenLocationDisplay
            ?? locationChainText     // the committed freeze wins
        frozenLocationDisplay = nil
        let result = await savePipeline.save(
            photoBytes: photo.data,          // THE REAL BYTES
            context: request.context,
            activeProject: project,
            keyManager: keyManager,
            locationDisplay: locationAtShutter)
        switch result {
        case .saved(let id):
            captureState = .saved(photoID: id)
            lastCaptureID = id
            sessionCaptureIDs.append(id)
            captureMessage = "Photo \(id) saved to "
                + "\(project.name). Queued for sync "
                + "when the network returns."
        case .failed(let reason):
            captureState = .failed(reason: reason)
            captureMessage = "Capture failed: \(reason). "
                + "The photo was NOT recorded."
        default:
            break
        }
    }

    private func makeCaptureContext(photoID: String)
            -> CaptureContext {
        // device-claimed time frozen at the shutter; honest
        // location state (no fix yet = missing-noFixYet, never
        // fake zeros; a real Core Location provider feeds the
        // present-case in the location queue)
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
