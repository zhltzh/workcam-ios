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

    // the backend's REAL report vocabulary (the six-type engine,
    // TM-03 D06 + the IS26 samples)
    private let types = [
        "site_photo": "Site Photo Report",
        "inspection": "Inspection Report",
        "evidence": "Evidence Report",
        "measurement": "Measurement Report",
        "before_after": "Before/After Report",
        "project_summary": "Project Summary",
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
        do {
            let renderer = OfflineReportRenderer(
                pageKind: pageSize)
            let url = try renderer.render(
                project: project,
                photos: included,
                reportType: reportType,
                reportNumber: reportNumber)
            previewURL = url
            previewData = try? Data(contentsOf: url)
        } catch {
            errorText = "Report generation failed: \(error). "
                + "Nothing was exported."
        }
        generating = false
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
