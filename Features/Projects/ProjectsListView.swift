// WORKCAM PRODUCT SOURCE - D01/D02/D03/D06 the Jobs home:
// projects list, creation, archive + search. Windows-owned.
//
// FIELD CONTRACT: the project list is the second screen a
// foreman opens (after the camera); creation is THREE fields
// (name/site/description) - no ceremony - and archived projects
// move out of the way without disappearing.

import SwiftUI
import WorkCamModels
import WorkCamSync

struct ProjectsListView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var assembly: ProductAssembly

    @State private var searchText = ""
    @State private var showArchive = false
    @State private var showCreate = false
    @State private var createError: String?

    var body: some View {
        List {
            if appState.projects.isEmpty {
                emptyState
            } else {
                ForEach(filtered) { project in
                    NavigationLink {
                        // D10: project -> photos -> shoot
                        // (the full navigation loop)
                        ProjectDetailView(project: project)
                    } label: {
                        ProjectRow(project: project,
                                   isActive: appState
                                       .activeProject?
                                       .projectID
                                       == project.projectID)
                    }
                    .accessibilityIdentifier(
                        "projects_row_\(project.projectID)")
                }
                if showArchive, !archived.isEmpty {
                    Section("Archived") {
                        ForEach(archived) { project in
                            NavigationLink {
                                // B03: the archived project's
                                // photos/evidence/history remain
                                // fully readable
                                ProjectDetailView(project: project)
                            } label: {
                                ProjectRow(project: project,
                                           isActive: false)
                            }
                            .swipeActions {
                                Button("Restore") {
                                    var active = project
                                    active.status = "active"
                                    try? assembly.projects
                                        .save(active)
                                    appState.projects =
                                        assembly.projects
                                        .list(includeDeleted:
                                            false)
                                }
                                .tint(.green)
                                .accessibilityIdentifier(
                                    "projects_restore_\(project.projectID)")
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $searchText,
                    prompt: "Search projects")
        .navigationTitle("Jobs")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showCreate = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityIdentifier("projects_create_button")
            }
            ToolbarItem(placement: .secondaryAction) {
                Button(showArchive ? "Hide Archived"
                                   : "Show Archived") {
                    showArchive.toggle()
                }
            }
        }
        .sheet(isPresented: $showCreate) {
            ProjectCreateView()
        }
        .task {
            appState.projects = assembly.projects
                .list(includeDeleted: false)
        }
        .alert("Could not create project",
               isPresented: .init(get: { createError != nil },
                                  set: { _ in createError = nil })) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(createError ?? "")
        }
    }

    private var filtered: [ProjectRecord] {
        guard !searchText.isEmpty else {
            return appState.projects
        }
        return appState.projects.filter {
            $0.name.localizedCaseInsensitiveContains(
                searchText)
            || $0.siteAddress
                .localizedCaseInsensitiveContains(searchText)
        }
    }

    private var archived: [ProjectRecord] {
        // B03: the REAL archived population - a status flip the
        // SQLite repository reads back (the hardcoded-empty
        // placeholder is gone; a lock, not a delete)
        assembly.projects.list(includeDeleted: true)
            .filter { $0.status == "archived" }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No projects", systemImage: "folder")
        } description: {
            Text("Create your first job site to start "
                 + "capturing.")
        } actions: {
            Button("New Project") { showCreate = true }
                .accessibilityIdentifier(
                    "projects_empty_create")
        }
    }
}

struct ProjectRow: View {
    let project: ProjectRecord
    let isActive: Bool

    var body: some View {
        HStack {
            Image(systemName: isActive
                  ? "folder.fill" : "folder")
                .foregroundStyle(isActive ? .accent : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(project.name)
                    .font(.body.weight(.medium))
                if !project.siteAddress.isEmpty {
                    Text(project.siteAddress)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if isActive {
                Text("Active")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule()
                        .fill(.tint.opacity(0.15)))
                    .foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: - D02 creation: three fields, no ceremony

struct ProjectCreateView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var assembly: ProductAssembly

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
                            "project_create_name")
                    TextField("Site address", text: $site)
                        .accessibilityIdentifier(
                            "project_create_site")
                }
                Section("Notes") {
                    TextField("Optional description",
                              text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .navigationTitle("New Project")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        create()
                    }
                    .disabled(name.trimmingCharacters(
                            in: .whitespaces).isEmpty)
                    .accessibilityIdentifier(
                        "project_create_confirm")
                }
            }
            .alert("Could not create project",
                   isPresented: .init(get: { errorText != nil },
                                      set: { _ in
                                          errorText = nil })) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(errorText ?? "")
            }
        }
    }

    private func create() {
        do {
            try appState.createProject(
                name: name,
                description: notes,
                siteAddress: site)
            dismiss()
        } catch {
            errorText = String(describing: error)
        }
    }
}
