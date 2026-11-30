// WORKCAM PRODUCT SOURCE - B03 unified AppState.
// Windows-owned product file. The single source of truth the
// SwiftUI screens observe; the model types come from
// WorkCamModels (the 288-suite package) instead of parallel
// app-local structs - one ProjectRecord, one PhotoRecord.
//
// Offline-first: the state mutates LOCALLY first (repository +
// outbox), the network drains when it can. The UI NEVER shows
// "synced" for unconfirmed operations (the receipt vocabulary
// is the gate).

import SwiftUI
import WorkCamModels
import WorkCamSync

@MainActor
final class AppState: ObservableObject {
    @Published var projects: [ProjectRecord] = []
    @Published var activeProject: ProjectRecord?
    @Published var locationSelection: LocationPath?
    @Published var offline: OfflineState = .unknown

    // B13: the tab is observed state so batch flows can route the
    // user (Jobs -> Report) without reaching into the shell.
    @Published var selectedTab: AppTab = .shoot

    // B13: the batch report pick - the photo IDs chosen in Jobs,
    // consumed by the Report screen's generate(). nil = generate
    // uses the whole active project.
    @Published var pendingReportPhotoIDs: Set<String>?
    @Published var pendingReportProjectID: String?

    private let assembly: ProductAssembly

    init(assembly: ProductAssembly) {
        self.assembly = assembly
    }

    // MARK: - projects (D queue + B01/F11: the project ops ride
    // the outbox like every other mutation)

    func createProject(name: String, description: String,
                       siteAddress: String) throws {
        let id = assembly.nextID(prefix: "proj")
        let now = Date()
        let record = ProjectRecord(
            projectID: id,
            name: name,
            description: description,
            siteAddress: siteAddress,
            status: "active",
            revision: 1,
            createdAt: now,
            updatedAt: now)
        try assembly.projects.save(record)

        // B01/F11: the creation syncs (offline-first: the op
        // queues, drains when the network exists). The payload
        // is the backend's real ProjectCreateOp shape.
        let opID = assembly.nextID(prefix: "op")
        let payload = ProjectOpPayloads.create(
            operationID: opID, localID: id, name: name,
            description: description, siteAddress: siteAddress)
        try assembly.outbox.enqueue(OutboxOperation(
            operationID: opID,
            op: "project_create",
            payloadJSON: payload,
            dependsOn: []))

        projects = assembly.projects.list(includeDeleted: false)
        activeProject = record
    }

    /// B01: edit an existing project. The revision bumps (the
    /// new version intent); the update op rides the outbox with
    /// expected_revision = the revision the user STARTED from
    /// (the server's CAS gate decides - a stale base produces an
    /// honest conflict, never a silent overwrite).
    func editProject(_ original: ProjectRecord,
                     name: String, description: String,
                     siteAddress: String) throws {
        var updated = original
        updated.name = name
        updated.description = description
        updated.siteAddress = siteAddress
        updated.revision += 1
        updated.updatedAt = Date()
        try assembly.projects.save(updated)

        // F11: the edit syncs only when the server binding
        // exists (the project_create receipt writes the id_map).
        // Unbound = local-only until the creation syncs - the
        // honest limitation, never a fabricated server id.
        if let serverID = assembly.serverProjectID(
                for: original.projectID) {
            let opID = assembly.nextID(prefix: "op")
            let payload = ProjectOpPayloads.update(
                operationID: opID,
                serverProjectID: serverID,
                expectedRevision: original.revision,
                name: name, description: description,
                siteAddress: siteAddress)
            try assembly.outbox.enqueue(OutboxOperation(
                operationID: opID,
                op: "project_update",
                payloadJSON: payload,
                dependsOn: []))
        }

        projects = assembly.projects.list(includeDeleted: false)
        if activeProject?.projectID == updated.projectID {
            activeProject = updated
        }
    }

    func select(_ project: ProjectRecord) {
        activeProject = project
    }

    /// F11/B03: archive syncs (the same lock-not-delete contract
    /// server-side). Unbound projects stay local-only until the
    /// creation op syncs - the honest absence.
    func archiveProject(_ project: ProjectRecord) throws {
        var archived = project
        archived.status = "archived"
        archived.updatedAt = Date()
        try assembly.projects.save(archived)
        enqueueProjectStateOp("project_archive", project: project)

        projects = assembly.projects.list(includeDeleted: false)
        if activeProject?.projectID == archived.projectID {
            activeProject = nil
        }
    }

    /// B03: restore syncs too (archived -> active is a deliberate
    /// CAS-checked event, never a side effect).
    func restoreProject(_ project: ProjectRecord) throws {
        var active = project
        active.status = "active"
        active.updatedAt = Date()
        try assembly.projects.save(active)
        enqueueProjectStateOp("project_restore", project: project)

        projects = assembly.projects.list(includeDeleted: false)
    }

    /// The shared state-op path (archive/restore): bound projects
    /// enqueue the op with the base revision; unbound ones are
    /// honestly local-only.
    private func enqueueProjectStateOp(_ op: String,
                                        project: ProjectRecord) {
        guard let serverID = assembly.serverProjectID(
                for: project.projectID) else { return }
        let opID = assembly.nextID(prefix: "op")
        let payload = op == "project_archive"
            ? ProjectOpPayloads.archive(
                operationID: opID, serverProjectID: serverID,
                expectedRevision: project.revision)
            : ProjectOpPayloads.restore(
                operationID: opID, serverProjectID: serverID,
                expectedRevision: project.revision)
        try? assembly.outbox.enqueue(OutboxOperation(
            operationID: opID,
            op: op,
            payloadJSON: payload,
            dependsOn: []))
    }

    // MARK: - capture metadata (C09: project/area/floor chosen
    // BEFORE the shutter so a photo is never orphaned)

    func captureContextReady() -> Bool {
        activeProject != nil
    }

    // MARK: - offline state (C13/J queue)

    func setOnline(_ online: Bool) {
        offline = online ? .online : .offline
    }
}
