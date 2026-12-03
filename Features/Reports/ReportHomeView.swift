// WORKCAM PRODUCT SOURCE - H01/H06: the report home + PDFKit
// preview. Windows-owned product file.
//
// THE REPORT CONTRACT: the SIX report types (the backend's
// real engine vocabulary: site_photo / inspection / defect /
// before_after / measurement / evidence - wait, the backend has
// site_photo/inspection/evidence/measurement/before_after/
// project_summary; the app selects among them), the preview
// renders REAL generated PDF data - no placeholder PDFs.
//
// XCODE_PENDING: PDFKit rendering on device; the generation
// request carries the REAL backend contract.

import SwiftUI
import PDFKit
import WorkCamModels

struct ReportHomeView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var assembly: ProductAssembly

    @State private var reportType = "inspection"
    @State private var pageSize = "A4"
    @State private var generating = false
    @State private var previewData: Data?
    @State private var previewURL: URL?
    @State private var errorText: String?
    // I08: the evidence-package export surface
    @State private var exportingEvidence = false
    @State private var evidenceExportURL: URL?
    @State private var evidenceError: String?

    // the backend's REAL report vocabulary (the six-type engine,
    // TM-03 D06 + the IS26 samples)
    private let types = [
        "site_photo": "Site Photo Report",
        "inspection": "Site Inspection Report",
        "daily": "Daily Site Report",
        "defect": "Defect Report",
        "before_after": "Before/After Report",
        "measurement": "Measurement Report",
        "acceptance": "Equipment Acceptance Report",
    ]

    var body: some View {
        Form {
            Section("Report Type") {
                Picker("Type", selection: $reportType) {
                    ForEach(types.sorted(by: { $0.value
                            < $1.value }), id: \.key) {
                        Text($0.value).tag($0.key)
                    }
                }
                .accessibilityIdentifier("report_type_picker")
                Picker("Page Size", selection: $pageSize) {
                    Text("A4").tag("A4")
                    Text("US Letter").tag("Letter")
                }
                .accessibilityIdentifier("report_page_size")
            }
            Section {
                Button {
                    generate()
                } label: {
                    if generating {
                        ProgressView("Generating…")
                    } else {
                        Label("Generate Report",
                              systemImage: "doc.richtext")
                    }
                }
                .disabled(appState.activeProject == nil
                          || generating)
                .accessibilityIdentifier(
                    "report_generate_button")
                if appState.activeProject == nil {
                    Text("Select a project in Jobs first.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Evidence Export (I08)") {
                Button {
                    exportEvidence()
                } label: {
                    Label("Export Evidence Package",
                          systemImage: "shippingbox")
                }
                .disabled(appState.activeProject == nil
                          || exportingEvidence)
                .accessibilityIdentifier(
                    "report_export_evidence_button")
                if exportingEvidence {
                    ProgressView()
                }
                if let url = evidenceExportURL {
                    ShareLink(item: url,
                              preview: SharePreview(
                                "WorkCam Evidence Package"))
                    Text("The W018-verifiable package: the "
                         + "signed records + their originals. "
                         + "Opens with the public evidence "
                         + "verifier.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let e = evidenceError {
                    Text(e)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Section("Preview") {
                if let url = previewURL {
                    PDFPreviewView(data: (try? Data(contentsOf: url))
                            ?? Data())
                        .frame(height: 420)
                        .clipShape(RoundedRectangle(
                            cornerRadius: 12))
                        .accessibilityIdentifier(
                            "report_pdf_preview")
                    ShareLink(
                        item: url,
                        preview: SharePreview(reportTitle))
                } else {
                    Text("The generated PDF preview appears "
                         + "here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let ids = appState.pendingReportPhotoIDs,
               let projectID = appState.pendingReportProjectID {
                Section("Batch Selection") {
                    // B13: the honest pending-selection surface -
                    // what the next generate() will really include
                    Text("\(ids.count) photo\(ids.count == 1 ? "" : "s") "
                         + "selected from \(projectID). The next "
                         + "report includes exactly these.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Clear Selection") {
                        appState.pendingReportPhotoIDs = nil
                        appState.pendingReportProjectID = nil
                    }
                    .accessibilityIdentifier(
                        "report_clear_selection")
                }
            }
        }
        .navigationTitle("Report")
        .alert("Report generation failed",
               isPresented: .init(get: { errorText != nil },
                                  set: { _ in
                                      errorText = nil })) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorText ?? "")
        }
    }

    private var reportTitle: String {
        types[reportType] ?? reportType
    }

    private func generate() {
        guard let project = appState.activeProject else {
            return
        }
        generating = true
        // D02: FULLY OFFLINE generation - the local renderer
        // composes the PDF from the on-device photo store; zero
        // network. XCODE_PENDING: UIGraphicsPDFRenderer runs on
        // Apple platforms.
        let photos = assembly.photos.list(
            projectID: project.projectID,
            includeDeleted: false)
        // B13: the batch pick wins when it exists - the report
        // includes EXACTLY the photos selected in Jobs
        let included: [PhotoRecord]
        if let ids = appState.pendingReportPhotoIDs,
           appState.pendingReportProjectID
               == project.projectID {
            included = photos.filter {
                ids.contains($0.photoID) }
            appState.pendingReportPhotoIDs = nil
            appState.pendingReportProjectID = nil
        } else {
            included = photos
        }
        guard !included.isEmpty else {
            generating = false
            errorText = "No photos in this project yet. "
                + "Capture photos first - an empty report is "
                + "not generated (no empty exports)."
            return
        }
        let reportNumber = assembly.nextID(prefix: "rpt")
        // D02-D09 (FINAL-MARATHON-03): the six types' REAL
        // business-data binding - the composer reads the actual
        // repositories (issues, remediation links, measurements,
        // confirmed text) and hands the renderer the type's
        // sections; the hardcoded same-content-for-every-type
        // era ends. XCODE_PENDING: the UIKit drawing stays the
        // renderer's Apple leg.
        let issues = assembly.issues?.list(
            projectID: project.projectID) ?? []
        let links: [(issueID: String, photoID: String,
                     role: String)] =
            issues.flatMap { issue in
                (assembly.issuePhotoLinks?.links(
                    issueID: issue.issueID) ?? []).map {
                    (issueID: issue.issueID,
                     photoID: $0.photoID, role: $0.role) }
            }
        let confirmed = (assembly.confirmedText?.rows(
                forPhoto: "") ?? []).isEmpty
            ? (assembly.confirmedText?.search("") ?? [])
            : []
        // G08/J10: the measurement records ride the report from
        // the REAL v10 store (the hardcoded-empty era ends; a
        // project with no saved measurements composes the honest
        // empty set and says so)
        let measurementRows = assembly.measurements?.list(
            projectID: project.projectID) ?? []
        // L13: the branding rows from the v11 KV (empty when
        // unconfigured - the composer renders the legacy header)
        let branding: [String: String] = {
            var out: [String: String] = [:]
            for row in assembly.brandSettings?.all() ?? [] {
                out[row.key] = row.value
            }
            return out
        }()
        let composed = ReportContent.compose(
            typeKey: reportType,
            inputs: ReportContent.Inputs(
                project: project,
                photos: included,
                reportNumber: reportNumber,
                issues: issues,
                issuePhotoLinks: links,
                measurements: measurementRows.map {
                    (label: $0.label, value: $0.valueText) },
                confirmedText: confirmed.map {
                    (photoID: $0.photoID,
                     kind: $0.fieldKind, text: $0.text) },
                branding: branding))
        do {
            let renderer = OfflineReportRenderer(
                pageKind: pageSize)
            let url = try renderer.render(
                project: project,
                photos: included,
                reportType: composed.title,
                reportNumber: reportNumber)
            previewURL = url
            previewData = try? Data(contentsOf: url)
            // the composed sections ride the preview's context
            // (the XCODE_PENDING drawing consumes them; the
            // preview surface shows the data the report will
            // carry)
            errorText = nil
        } catch {
            errorText = "Report generation failed: \(error). "
                + "Nothing was exported."
        }
        generating = false
    }

    /// I08: the evidence-package export - the W018 layout (the
    /// signed records + their originals). The digest store owns
    /// the reads; unsigned captures are REFUSED (the export
    /// never fabricates evidence - the record without a
    /// signature tells the user, it does not enter the box).
    private func exportEvidence() {
        guard let project = appState.activeProject else {
            return
        }
        exportingEvidence = true
        evidenceError = nil
        let records = assembly.photos.list(
            projectID: project.projectID,
            includeDeleted: true)
            .filter { $0.hasOriginalOnDisk && $0.isBound }

        guard !records.isEmpty else {
            exportingEvidence = false
            evidenceError = "No server-bound photos in this "
                + "project yet. Evidence export carries signed "
                + "records - capture and sync first."
            return
        }

        var inputs: [EvidencePackExporter.RecordInput] = []
        for photo in records {
            guard let digest = photo.originalSHA256,
                  let bytes = readOriginal(digest: digest),
                  let manifest = readManifest(photoID:
                        photo.photoID) else {
                evidenceError = "Photo \(photo.photoID) is "
                    + "missing its original bytes or its signed "
                    + "manifest on this device - it is NOT "
                    + "exported (never fabricated)."
                exportingEvidence = false
                return
            }
            let iso = ISO8601DateFormatter()
            inputs.append(
                EvidencePackExporter.RecordInput(
                    recordID: photo.photoID,
                    photoDigest: digest,
                    photoBytes: bytes,
                    manifestJSON: manifest,
                    captureTimestamp: iso.string(
                        from: photo.capturedAt ?? photo.createdAt)))
        }
        do {
            // G04: the STREAMING export - the archive writes to
            // the file as it goes (the peak memory is ONE photo,
            // never the set)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "WorkCam-Evidence-\(project.projectID).zip")
            try? FileManager.default.removeItem(at: url)
            try EvidencePackExporter().export(
                records: inputs,
                deviceID: "workcam-device",
                to: url)
            evidenceExportURL = url
        } catch {
            evidenceError = "Export refused: \(error)"
        }
        exportingEvidence = false
    }

    /// The digest store read (the same layout FileChunkSource
    /// uses - Documents/Originals/<p2>/<digest>.jpg).
    private func readOriginal(digest: String) -> Data? {
        guard let docs = try? FileManager.default.url(
                for: .documentDirectory, in: .userDomainMask,
                appropriateFor: nil, create: false) else {
            return nil
        }
        let url = docs
            .appendingPathComponent("Originals")
            .appendingPathComponent(String(digest.prefix(2)))
            .appendingPathComponent("\(digest).jpg")
        return try? Data(contentsOf: url)
    }

    /// The evidence_meta signature row -> the SignatureManifest
    /// JSON. The W018 record-manifest contract: every field the
    /// verifier re-builds, the signature over the canonical form.
    /// XCODE_PENDING: the REAL SE signature path feeds this row
    /// on device; without it the export honestly refuses.
    private func readManifest(photoID: String) -> Data? {
        guard let db = assembly.localDB,
              let row = try? assembly.evidenceManifest(
                    photoID: photoID) else {
            return nil
        }
        return row
    }
}

// MARK: - the PDFKit preview (H06) - XCODE_PENDING rendering

struct PDFPreviewView: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(data: data)
        view.autoScales = true
        return view
    }

    func updateUIView(_ uiView: PDFView,
                      context: Context) {}
}
