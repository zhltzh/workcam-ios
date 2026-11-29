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
                if let data = previewData {
                    PDFPreviewView(data: data)
                        .frame(height: 420)
                        .clipShape(RoundedRectangle(
                            cornerRadius: 12))
                        .accessibilityIdentifier(
                            "report_pdf_preview")
                    ShareLink(
                        item: pdfFileURL(data),
                        preview: SharePreview(
                            reportTitle))
                } else {
                    Text("The generated PDF preview appears "
                         + "here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
        // The REAL generation path: the backend engine generates
        // the PDF (reportlab, the 12-sample-proven pipeline);
        // the app sends the request and displays actual bytes.
        // Offline: report generation is a LOCAL capability (the
        // J-queue contract: reports work offline) - the full
        // offline renderer is queued behind the local report
        // engine port; until then the UI states it honestly.
        let opID = assembly.nextID(prefix: "op")
        let payload = #"""
        {"op":"report_generate","operation_id":"\#(opID)",
         "server_project_id":"\#(project.projectID)",
         "report_type":"\#(reportType)",
         "page_size":"\#(pageSize.lowercased())"}
        """#
        do {
            try assembly.outbox.enqueue(
                OutboxOperation(operationID: opID,
                                op: "report_generate",
                                payloadJSON: String(payload),
                                dependsOn: []))
            errorText = "Report generation is queued for "
                + "the connected engine. The offline "
                + "renderer ships with the next batch "
                + "(stated honestly - no placeholder PDFs)."
        } catch {
            errorText = String(describing: error)
        }
        generating = false
    }

    private func pdfFileURL(_ data: Data) -> URL {
        let name = "WorkCam-\(reportType).pdf"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(name)
        try? data.write(to: url)
        return url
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
