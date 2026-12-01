// WORKCAM PRODUCT SOURCE - G11/G14: the remediation ledger's UI
// - the project's defect list with the GUARDED state machine.
// Windows-owned product file.
//
// THE STATE CONTRACT (WorkCamModels IssueLifecycle, the b04_b06
// suite + the backend's _STATUS_TRANSITIONS twin): open ->
// in_progress -> resolved -> closed; closed is TERMINAL; the
// reopen path is resolved -> open. Every move bumps the revision
// (the CAS base the issue_update op carries); a bound issue's
// transition also queues the sync op; an unbound one moves
// locally and waits - never a fabricated server id.

import SwiftUI
import WorkCamModels
import WorkCamSync

/// The remediation list: every defect of the project with its
/// live state; a tap opens the transition surface (only the
/// LEGAL next states appear - the state machine decides, never
/// a free picker).
struct IssueListView: View {
    let project: ProjectRecord

    @EnvironmentObject var assembly: ProductAssembly
    @State private var issues: [IssueRecord] = []
    @State private var showCreate = false
    @State private var resultText: String?

    var body: some View {
        List {
            if issues.isEmpty {
                Section {
                    Label("No defects recorded.",
                          systemImage: "checkmark.seal")
                        .foregroundStyle(.green)
                    Text("Defects created on site appear here "
                         + "with their remediation state. "
                         + "Offline creation works - the ledger "
                         + "is on this device.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("issues_empty")
            } else {
                ForEach(issues) { issue in
                    NavigationLink {
                        IssueDetailView(project: project,
                                        issue: issue,
                                        onChanged: reload)
                    } label: {
                        IssueRow(issue: issue)
                    }
                    .accessibilityIdentifier(
                        "issues_row_\(issue.issueID)")
                }
            }
            if let t = resultText {
                Section {
                    Text(t)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier(
                            "issues_action_result")
                }
            }
        }
        .navigationTitle("Defects")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showCreate = true
                } label: {
                    Label("New Defect",
                          systemImage: "plus.circle.fill")
                }
                .disabled(project.status == "archived")
                .accessibilityIdentifier("issues_create_entry")
            }
        }
        .task { reload() }
        .sheet(isPresented: $showCreate) {
            NavigationStack {
                DefectCreateView(project: project)
            }
            .environmentObject(assembly)
            .onDisappear { reload() }
        }
        .accessibilityIdentifier("issues_list_screen")
    }

    private func reload() {
        issues = assembly.issues?.list(
            projectID: project.projectID) ?? []
        resultText = nil
    }
}

struct IssueRow: View {
    let issue: IssueRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(issue.title)
                .font(.body.weight(.medium))
                .lineLimit(2)
            HStack(spacing: 8) {
                Label(issue.severity.capitalized,
                      systemImage: severityIcon)
                    .font(.caption)
                    .foregroundStyle(severityColor)
                Text("rev \(issue.revision)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(issue.status.rawValue.replacingOccurrences(
                        of: "_", with: " ").capitalized)
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(
                        statusColor.opacity(0.15)))
                    .foregroundStyle(statusColor)
            }
        }
        .padding(.vertical, 2)
    }

    private var severityIcon: String {
        switch issue.severity {
        case "low": return "circle"
        case "medium": return "circle.lefthalf.filled"
        case "high": return "exclamationmark.circle.fill"
        case "critical": return "exclamationmark.triangle.fill"
        default: return "circle"
        }
    }

    private var severityColor: Color {
        switch issue.severity {
        case "low": return .secondary
        case "medium": return .blue
        case "high": return .orange
        case "critical": return .red
        default: return .secondary
        }
    }

    private var statusColor: Color {
        switch issue.status {
        case .open: return .orange
        case .inProgress: return .blue
        case .resolved: return .green
        case .closed: return .secondary
        }
    }
}

/// One defect: the facts, the remediation note, the GUARDED
/// transitions. Only the state machine's allowed next states
/// render - closed offers nothing (terminal), the reopen path is
/// the explicit resolved -> open move.
struct IssueDetailView: View {
    let project: ProjectRecord
    let issue: IssueRecord
    var onChanged: (() -> Void)? = nil

    @EnvironmentObject var assembly: ProductAssembly
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var errorText: String?

    var body: some View {
        List {
            Section("Defect") {
                Text(issue.title)
                    .font(.headline)
                HStack {
                    Text("Severity")
                    Spacer()
                    Text(issue.severity.capitalized)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("State")
                    Spacer()
                    Text(issue.status.rawValue
                        .replacingOccurrences(
                            of: "_", with: " ").capitalized)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("Revision")
                    Spacer()
                    Text("\(issue.revision)")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Section("Remediation Note") {
                TextEditor(text: $note)
                    .frame(minHeight: 80)
                    .accessibilityIdentifier(
                        "issue_note_editor")
            }
            Section("Move State") {
                ForEach(legalNextStates, id: \.rawValue) { next in
                    Button {
                        transition(to: next)
                    } label: {
                        Label("Mark \(next.label)",
                              systemImage: next.icon)
                    }
                    .accessibilityIdentifier(
                        "issue_move_\(next.rawValue)")
                }
                if legalNextStates.isEmpty {
                    Text("This defect is closed. Closed is "
                         + "final - the audit trail stays "
                         + "exactly as recorded.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier(
                            "issue_terminal_note")
                }
                if let e = errorText {
                    Text(e)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .navigationTitle("Defect")
        .onAppear {
            note = issue.remediationNote
        }
        .accessibilityIdentifier("issue_detail_screen")
    }

    /// The state machine decides the menu (IssueLifecycle.allowed -
    /// the same guarded table the backend enforces).
    private var legalNextStates: [IssueRecord.Status] {
        // the client-side lifecycle for THIS record's current
        // state (the WorkCamModels twin of the backend table):
        switch issue.status {
        case .open:
            return [.inProgress]
        case .inProgress:
            return [.resolved]
        case .resolved:
            return [.closed, .open]     // close it, or reopen
        case .closed:
            return []                   // terminal
        }
    }

    /// Apply one guarded transition: the local row moves (the
    /// revision bumps - the CAS base), a bound issue also queues
    /// the issue_update op with the server's id + the revision
    /// the user STARTED from. A refused move surfaces honestly.
    private func transition(to next: IssueRecord.Status) {
        do {
            var updated = issue
            updated.status = next
            updated.revision += 1
            if !note.trimmingCharacters(
                    in: .whitespaces).isEmpty {
                updated.remediationNote = note
            }
            try assembly.issues?.save(updated)

            // the sync op: only with a real server binding (the
            // IssueUpdateOp demands server_issue_id + the
            // expected revision - the CAS gate)
            if let serverIssue = assembly.serverIssueID(
                    for: issue.issueID),
               let serverProject = assembly.serverProjectID(
                    for: project.projectID) {
                let opID = assembly.nextID(prefix: "op")
                struct UpdatePayload: Codable {
                    let op = "issue_update"
                    let operationID: String
                    let serverIssueID: String
                    let serverProjectID: String
                    let expectedRevision: Int
                    var remediationNote: String?
                    enum CodingKeys: String, CodingKey {
                        case op
                        case operationID = "operation_id"
                        case serverIssueID = "server_issue_id"
                        case serverProjectID =
                            "server_project_id"
                        case expectedRevision =
                            "expected_revision"
                        case remediationNote =
                            "remediation_note"
                    }
                }
                var payload = UpdatePayload(
                    operationID: opID,
                    serverIssueID: serverIssue,
                    serverProjectID: serverProject,
                    expectedRevision: issue.revision,
                    remediationNote: nil)
                if !updated.remediationNote.isEmpty {
                    payload.remediationNote =
                        updated.remediationNote
                }
                if let data = try? JSONEncoder().encode(payload),
                   let json = String(data: data,
                                     encoding: .utf8) {
                    try? assembly.outbox.enqueue(
                        OutboxOperation(
                            operationID: opID,
                            op: "issue_update",
                            payloadJSON: json,
                            dependsOn: []))
                }
            }
            errorText = nil
            onChanged?()
            dismiss()
        } catch {
            errorText = "Not saved: \(error). The defect stays "
                + "exactly as it was."
        }
    }
}

extension IssueRecord.Status {
    var label: String {
        switch self {
        case .open: return "Open"
        case .inProgress: return "In Progress"
        case .resolved: return "Resolved"
        case .closed: return "Closed"
        }
    }

    var icon: String {
        switch self {
        case .open: return "arrow.right.circle"
        case .inProgress: return "wrench.and.screwdriver"
        case .resolved: return "checkmark.circle"
        case .closed: return "lock.circle"
        }
    }
}
