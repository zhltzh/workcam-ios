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

    // MARK: - projects (D queue)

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
        projects = assembly.projects.list(includeDeleted: false)
        activeProject = record
    }

    func select(_ project: ProjectRecord) {
        activeProject = project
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
