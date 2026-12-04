// WORKCAM PRODUCT SOURCE - E06/E07: the defect (issue) creation
// + editing surface. Windows-owned product file.
//
// The business model is the WorkCamModels IssueRecord-family
// (the b04_b06-suite rules: severity vocabulary, guarded
// transitions, history). This screen creates + edits through
// the repository; no parallel state machine exists here.

import SwiftUI
import WorkCamModels
import WorkCamSync

struct DefectCreateView: View {
    let project: ProjectRecord

    @EnvironmentObject var assembly: ProductAssembly
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var severity = "medium"
    @State private var assignee = ""
    @State private var dueDate = Date()
    @State private var hasDueDate = false
    @State private var note = ""
    @State private var errorText: String?

    private let severities = ["low", "medium", "high",
                              "critical"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Defect") {
                    TextField("Title", text: $title)
                        .accessibilityIdentifier(
                            "defect_title_field")
                    Picker("Severity", selection: $severity) {
                        ForEach(severities, id: \.self) {
                            Text($0.capitalized)
                        }
                    }
                    .accessibilityIdentifier(
                        "defect_severity_picker")
                }
                Section("Responsibility") {
                    TextField("Assignee (optional)",
                              text: $assignee)
                        .accessibilityIdentifier(
                            "defect_assignee_field")
                    Toggle("Has deadline", isOn: $hasDueDate)
                    if hasDueDate {
                        DatePicker("Due",
                                   selection: $dueDate,
                                   displayedComponents: .date)
                    }
                }
                Section("Notes") {
                    TextField("What was found",
                              text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .navigationTitle("New Defect")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { create() }
                        .disabled(title
                            .trimmingCharacters(
                                in: .whitespaces).isEmpty)
                        .accessibilityIdentifier(
                            "defect_confirm")
                }
            }
            .alert("Could not create defect",
                   isPresented: .init(
                    get: { errorText != nil },
                    set: { _ in errorText = nil })) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(errorText ?? "")
            }
        }
    }

    /// The creation routes through the OUTBOX as an
    /// issue_create op (offline-first, the same wire vocabulary
    /// the real backend accepts) - the defect exists LOCALLY the
    /// moment the foreman taps Create; sync drains later.
    ///
    /// The payload is ENCODED, not hand-assembled: the JSONEncoder
    /// owns the escaping (the hand-built string had a real
    /// dropLast() bug that produced broken JSON - it never ran).
    private struct IssueCreatePayload: Codable {
        let op = "issue_create"
        let operationID: String
        let localID: String
        let serverProjectID: String
        let title: String
        let severity: String
        var assignee: String?
        var dueDate: String?
        var remediationNote: String?

        enum CodingKeys: String, CodingKey {
            case op, assignee, title, severity
            case operationID = "operation_id"
            case localID = "local_id"
            case serverProjectID = "server_project_id"
            case dueDate = "due_date"
            case remediationNote = "remediation_note"
        }
    }

    private func create() {
        let opID = assembly.nextID(prefix: "op")
        let issueID = assembly.nextID(prefix: "iss")
        let trimmedTitle = title.trimmingCharacters(
            in: .whitespaces)

        // the local row FIRST (offline-first: the defect exists
        // on site the moment the foreman taps Create - G10;
        // G11: the assignee + the optional due date ride the row)
        let record = IssueRecord(
            issueID: issueID,
            projectID: project.projectID,
            title: trimmedTitle,
            severity: severity,
            status: .open,
            remediationNote: note,
            assignee: assignee.trimmingCharacters(
                in: .whitespaces),
            dueDate: hasDueDate ? dueDate : nil,
            revision: 1,
            createdAt: Date())

        do {
            // the sync op: ONLY when the project's server binding
            // exists (the backend's IssueCreateOp demands a real
            // server_project_id; an unbound project has nothing
            // honest to send - the row stays local until the
            // project_create receipt writes the id_map)
            if let serverProject = assembly.serverProjectID(
                    for: project.projectID) {
                var payload = IssueCreatePayload(
                    operationID: opID,
                    localID: issueID,
                    serverProjectID: serverProject,
                    title: trimmedTitle,
                    severity: severity,
                    assignee: nil,
                    dueDate: nil)
                if !assignee.isEmpty {
                    payload.assignee = assignee
                }
                if hasDueDate {
                    payload.dueDate = ISO8601DateFormatter()
                        .string(from: dueDate)
                }
                if !note.isEmpty {
                    payload.remediationNote = note
                }
                let data = try JSONEncoder().encode(payload)
                guard let json = String(data: data,
                                        encoding: .utf8) else {
                    errorText = "Encoding failed - nothing queued."
                    return
                }
                // G10: the row AND the op commit in ONE
                // transaction (the C16 discipline)
                try assembly.commitIssue(
                    record: record,
                    operation: OutboxOperation(
                        operationID: opID,
                        op: "issue_create",
                        payloadJSON: json,
                        dependsOn: []))
            } else {
                // unbound project: the local row still commits -
                // the sync op follows when the server binding
                // exists (never a fabricated server id)
                guard let issueStore = assembly.issues else {
                    errorText = "The local database is "
                        + "unavailable - the defect was NOT "
                        + "saved."
                    return
                }
                try issueStore.save(record)
            }
            if errorText == nil {
                dismiss()
            }
        } catch {
            errorText = String(describing: error)
        }
    }
}
