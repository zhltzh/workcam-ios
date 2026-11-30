// WORKCAM PRODUCT SOURCE - B01/F11: the project edit surface +
// the project op payloads. Windows-owned product file.
//
// THE PAYLOAD DISCIPLINE (the DefectCreateView lesson): op
// payloads are ENCODED through Codable, never hand-assembled
// strings - the JSONEncoder owns the escaping and the field
// names live in ONE place (CodingKeys), matching the backend's
// ProjectCreateOp/ProjectUpdateOp contract verbatim
// (backend/app/api/sync.py).

import SwiftUI
import WorkCamModels
import WorkCamSync

// MARK: - the wire payloads (the backend's real shapes)

enum ProjectOpPayloads {

    struct CreatePayload: Codable {
        let op = "project_create"
        let operationID: String
        let localID: String
        let name: String
        let description: String
        let siteAddress: String

        enum CodingKeys: String, CodingKey {
            case op, name, description
            case operationID = "operation_id"
            case localID = "local_id"
            case siteAddress = "site_address"
        }
    }

    struct UpdatePayload: Codable {
        let op = "project_update"
        let operationID: String
        let serverProjectID: String
        let expectedRevision: Int
        let name: String
        let description: String
        let siteAddress: String

        enum CodingKeys: String, CodingKey {
            case op, name, description
            case operationID = "operation_id"
            case serverProjectID = "server_project_id"
            case expectedRevision = "expected_revision"
            case siteAddress = "site_address"
        }
    }

    struct ArchivePayload: Codable {
        let op = "project_archive"
        let operationID: String
        let serverProjectID: String
        let expectedRevision: Int

        enum CodingKeys: String, CodingKey {
            case op
            case operationID = "operation_id"
            case serverProjectID = "server_project_id"
            case expectedRevision = "expected_revision"
        }
    }

    struct RestorePayload: Codable {
        let op = "project_restore"
        let operationID: String
        let serverProjectID: String
        let expectedRevision: Int

        enum CodingKeys: String, CodingKey {
            case op
            case operationID = "operation_id"
            case serverProjectID = "server_project_id"
            case expectedRevision = "expected_revision"
        }
    }

    static func archive(operationID: String,
                        serverProjectID: String,
                        expectedRevision: Int) -> String {
        encode(ArchivePayload(
            operationID: operationID,
            serverProjectID: serverProjectID,
            expectedRevision: expectedRevision))
    }

    static func restore(operationID: String,
                        serverProjectID: String,
                        expectedRevision: Int) -> String {
        encode(RestorePayload(
            operationID: operationID,
            serverProjectID: serverProjectID,
            expectedRevision: expectedRevision))
    }

    static func create(operationID: String, localID: String,
                        name: String, description: String,
                        siteAddress: String) -> String {
        encode(CreatePayload(
            operationID: operationID, localID: localID,
            name: name, description: description,
            siteAddress: siteAddress))
    }

    static func update(operationID: String,
                       serverProjectID: String,
                       expectedRevision: Int,
                       name: String, description: String,
                       siteAddress: String) -> String {
        encode(UpdatePayload(
            operationID: operationID,
            serverProjectID: serverProjectID,
            expectedRevision: expectedRevision,
            name: name, description: description,
            siteAddress: siteAddress))
    }

    private static func encode<T: Encodable>(_ value: T)
            -> String {
        (try? JSONEncoder().encode(value))
            .flatMap { String(data: $0, encoding: .utf8) }
        ?? "{}"     // never enters the queue broken; the drain
                    // surfaces the empty-payload rejection
    }
}

// MARK: - B01: the edit sheet (the same three fields as create)

/// Edit is honest about what changed: the revision is displayed
/// (the next version number), and the save routes through the
/// repository + the outbox (the update op carries the revision
/// the user STARTED from - the server's CAS gate decides stale
/// bases with an honest conflict, never a silent overwrite).
struct ProjectEditView: View {
    let project: ProjectRecord
    var onSaved: (() -> Void)? = nil

    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var site = ""
    @State private var notes = ""
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Project") {
                    TextField("Name", text: $name)
                        .accessibilityIdentifier(
                            "project_edit_name")
                    TextField("Site address", text: $site)
                        .accessibilityIdentifier(
                            "project_edit_site")
                }
                Section("Notes") {
                    TextField("Optional description",
                              text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }
                Section {
                    // the honest revision surface: the next
                    // version, never a hidden bump
                    HStack {
                        Text("Next revision")
                        Spacer()
                        Text("\(project.revision + 1)")
                            .font(.body.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Text("If the server changed this project "
                         + "since you last synced, your edit "
                         + "surfaces as a conflict - the Sync "
                         + "screen decides what wins, nothing "
                         + "is overwritten silently.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Edit Project")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .disabled(name.trimmingCharacters(
                            in: .whitespaces).isEmpty)
                    .accessibilityIdentifier(
                        "project_edit_save")
                }
            }
            .onAppear {
                name = project.name
                site = project.siteAddress
                notes = project.description
            }
            .alert("Could not save project",
                   isPresented: .init(get: { errorText != nil },
                                      set: { _ in
                                          errorText = nil })) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(errorText ?? "")
            }
        }
        .accessibilityIdentifier("project_edit_sheet")
    }

    private func save() {
        do {
            try appState.editProject(
                project,
                name: name.trimmingCharacters(
                    in: .whitespaces),
                description: notes,
                siteAddress: site.trimmingCharacters(
                    in: .whitespaces))
            onSaved?()
            dismiss()
        } catch {
            errorText = String(describing: error)
        }
    }
}
