// WORKCAM PRODUCT SOURCE - C305/C310/C311/C313: flash, grid,
// level guides, watermark preview + templates + last-capture
// strip. Windows-owned product file.
//
// FIELD CONTRACT: every control is a 44pt+ touch target (gloves),
// high-contrast (sunlight), one-thumb reachable, and every state
// is honest (flash unavailable says so, never pretends).
//
// XCODE_PENDING: AVFoundation device torch + the SwiftUI canvas
// compile on Apple; the models + geometry + copy are product
// source.

import SwiftUI
import AVFoundation

// MARK: - flash model (C305)

enum FlashMode: String, CaseIterable {
    case off
    case on
    case auto

    var icon: String {
        switch self {
        case .off: return "flash.slash"
        case .on: return "flash"
        case .auto: return "a.circle"
        }
    }

    var label: String {
        switch self {
        case .off: return "Off"
        case .on: return "On"
        case .auto: return "Auto"
        }
    }
}

// MARK: - grid + level model (C305)

struct CameraGuides {
    var showGrid = false
    var showLevel = false
}

// MARK: - watermark template (C310/C311)

/// The five professional watermark templates (the backend's real
/// vocabulary: field / minimal / inspection / mea / custom).
enum WatermarkTemplate: String, CaseIterable {
    case field
    case minimal
    case inspection
    case mea
    case custom

    var displayName: String {
        switch self {
        case .field: return "Field"
        case .minimal: return "Minimal"
        case .inspection: return "Inspection"
        case .mea: return "MEA"
        case .custom: return "Custom"
        }
    }
}

/// The four corner positions (the product rule: the watermark is
/// a DERIVATIVE - the original is never touched).
enum WatermarkPosition: String, CaseIterable {
    case bottomLeft = "bottom_left"
    case bottomRight = "bottom_right"
    case topLeft = "top_left"
    case topRight = "top_right"

    var displayName: String {
        switch self {
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        }
    }
}

/// The watermark content model - what the preview renders and the
/// derivative writes (never the original).
struct WatermarkContent: Equatable {
    var projectName: String
    var locationLine: String
    var timestamp: Date
    var operatorName: String
    var template: WatermarkTemplate
    var position: WatermarkPosition

    public init(projectName: String, locationLine: String,
                timestamp: Date = Date(),
                operatorName: String = "",
                template: WatermarkTemplate = .field,
                position: WatermarkPosition = .bottomLeft) {
        self.projectName = projectName
        self.locationLine = locationLine
        self.timestamp = timestamp
        self.operatorName = operatorName
        self.template = template
        self.position = position
    }

    /// The rendered lines per template (the exact copy the
    /// derivative carries; minimal = fewer lines by design).
    var displayLines: [String] {
        let time = Self.timeFormatter.string(from: timestamp)
        switch template {
        case .minimal:
            return [projectName, time]
        case .field:
            return [projectName, locationLine, time]
        case .inspection:
            // a single-line interpolation (a string literal's
            // interpolation can never span lines in Swift)
            let inspector = operatorName.isEmpty
                ? "-" : operatorName
            return [projectName, locationLine, time,
                    "Inspector: \(inspector)"]
        case .mea:
            return [projectName, time, operatorName,
                    "MEA - Verified"]
        case .custom:
            return [projectName, locationLine, time, operatorName]
        }
    }

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()
}

// MARK: - the camera tools bar (C305 + C310/C311)

struct CameraToolsBar: View {
    @Binding var flash: FlashMode
    @Binding var guides: CameraGuides
    @Binding var watermark: WatermarkContent
    @Binding var showWatermarkSheet: Bool

    // the honest torch capability (set by the session controller)
    var torchAvailable: Bool = true

    var body: some View {
        HStack(spacing: 0) {
            toolButton(icon: flash.icon,
                       label: flash.label) {
                cycleFlash()
            }
            .accessibilityIdentifier("camera_flash_button")

            Divider().frame(height: 28)

            toolButton(icon: "grid",
                       label: guides.showGrid ? "Grid On" : "Grid") {
                guides.showGrid.toggle()
            }
            .accessibilityIdentifier("camera_grid_button")

            Divider().frame(height: 28)

            toolButton(icon: "level",
                       label: guides.showLevel ? "Level On" : "Level") {
                guides.showLevel.toggle()
            }
            .accessibilityIdentifier("camera_level_button")

            Divider().frame(height: 28)

            toolButton(icon: "square.text.bottomleft.filled",
                       label: watermark.template.displayName) {
                showWatermarkSheet = true
            }
            .accessibilityIdentifier("camera_watermark_button")
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .background(.black.opacity(0.6))
    }

    private func cycleFlash() {
        // the honest refusal: without torch hardware, the flash
        // control never pretends (stays .off, disabled visual)
        guard torchAvailable else { return }
        switch flash {
        case .off: flash = .on
        case .on: flash = .auto
        case .auto: flash = .off
        }
    }

    private func toolButton(icon: String, label: String,
                             action: @escaping () -> Void)
            -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                Text(label)
                    .font(.caption2)
            }
            .frame(minWidth: 72, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}

// MARK: - the watermark preview overlay (C310)

/// The LIVE preview: what the derivative WILL carry, rendered on
/// the camera preview. The original bytes are untouched by
/// construction (this overlay never writes).
struct WatermarkPreviewOverlay: View {
    let content: WatermarkContent

    var body: some View {
        VStack {
            if content.position == .topLeft
                    || content.position == .topRight {
                linesView
                Spacer()
            } else {
                Spacer()
                linesView
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var alignment: HorizontalAlignment {
        switch content.position {
        case .topLeft, .bottomLeft: return .leading
        case .topRight, .bottomRight: return .trailing
        }
    }

    private var hAlign: TextAlignment {
        switch content.position {
        case .topLeft, .bottomLeft: return .leading
        case .topRight, .bottomRight: return .trailing
        }
    }

    private var linesView: some View {
        VStack(alignment: alignment, spacing: 2) {
            ForEach(Array(content.displayLines.enumerated()),
                    id: \.offset) { _, line in
                Text(line)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.7), radius: 1)
                    .multilineTextAlignment(hAlign)
            }
        }
        .padding(8)
        .background(.black.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityIdentifier("camera_watermark_preview")
    }
}

// MARK: - the watermark config sheet (C311)

struct WatermarkConfigSheet: View {
    @Binding var content: WatermarkContent
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Template") {
                    Picker("Template",
                           selection: $content.template) {
                        ForEach(WatermarkTemplate.allCases,
                                id: \.self) { t in
                            Text(t.displayName).tag(t)
                        }
                    }
                    .accessibilityIdentifier(
                        "watermark_template_picker")
                }
                Section("Position") {
                    Picker("Position",
                           selection: $content.position) {
                        ForEach(WatermarkPosition.allCases,
                                id: \.self) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier(
                        "watermark_position_picker")
                }
                Section("Content") {
                    TextField("Project name",
                              text: $content.projectName)
                    TextField("Location",
                              text: $content.locationLine)
                    TextField("Operator",
                              text: $content.operatorName)
                }
                Section {
                    WatermarkPreviewOverlay(content: content)
                        .frame(height: 160)
                        .background(.gray.opacity(0.3))
                        .clipShape(RoundedRectangle(
                            cornerRadius: 8))
                } footer: {
                    Text("The watermark is written to the "
                        + "derivative photo. The original "
                        + "capture is never modified.")
                }
            }
            .navigationTitle("Watermark")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier(
                            "watermark_confirm")
                }
            }
        }
    }
}

// MARK: - the last-capture strip (C313)

/// The thumbnail strip of recent captures in this session -
/// reads the digest-addressed store (no fabricated thumbnails).
struct LastCaptureStrip: View {
    let photoIDs: [String]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(photoIDs.suffix(5), id: \.self) { id in
                PhotoThumbView(photo: PhotoRecord(
                    photoID: id, projectID: "",
                    originalSHA256: nil,
                    originalFilename: "\(id).jpg",
                    mimeType: "image/jpeg", byteSize: 0,
                    createdAt: Date()))
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .stroke(.white.opacity(0.4)))
            }
            if photoIDs.isEmpty {
                Text("No captures this session")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.black.opacity(0.5))
        .accessibilityIdentifier("camera_last_capture_strip")
    }
}
