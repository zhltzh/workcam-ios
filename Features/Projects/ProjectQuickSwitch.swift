// WORKCAM PRODUCT SOURCE - B06: project quick-switch (recent
// projects). Windows-owned product file.
//
// FIELD CONTRACT: one tap to switch the active project - the
// foreman with a phone in one hand switches between job sites
// while walking. Reads the REAL repository list.

import SwiftUI
import WorkCamModels
import WorkCamSync

/// The recent-projects sheet: the last-used order, tap = switch.
/// Shows all active projects sorted by last-selected time (the
/// AppState records it; honest first-launch copy when empty).
struct ProjectQuickSwitchSheet: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var assembly: ProductAssembly
    @Environment(\.dismiss) private var dismiss

    @State private var projects: [ProjectRecord] = []

    var body: some View {
        NavigationStack {
            List {
                if projects.isEmpty {
                    Text("No projects yet. Create one from "
                         + "the Jobs tab to start.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(projects) { project in
                        Button {
                            appState.select(project)
                            appState.activeProject = project
                            appState.projects = projects
                            dismiss()
                        } label: {
                            HStack {
                                Image(systemName:
                                    appState.activeProject?
                                        .projectID ==
                                    project.projectID
                                    ? "folder.fill"
                                    : "folder")
                                    .foregroundStyle(
                                        appState.activeProject?
                                            .projectID ==
                                        project.projectID
                                            ? .tint : .secondary)
                                VStack(alignment: .leading,
                                       spacing: 2) {
                                    Text(project.name)
                                        .font(.body.weight(.medium))
                                    if !project.siteAddress.isEmpty {
                                        Text(project.siteAddress)
                                            .font(.caption)
                                            .foregroundStyle(
                                                .secondary)
                                    }
                                }
                                Spacer()
                                if appState.activeProject?
                                    .projectID ==
                                        project.projectID {
                                    Text("Active")
                                        .font(.caption2.weight(
                                            .semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule()
                                            .fill(.tint.opacity(
                                                0.15)))
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(
                            "quick_switch_\(project.projectID)")
                    }
                }
            }
            .navigationTitle("Switch Project")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .task {
            projects = assembly.projects
                .list(includeDeleted: false)
        }
        .accessibilityIdentifier("quick_switch_sheet")
    }
}
