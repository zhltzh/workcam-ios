// WORKCAM PRODUCT SOURCE - D06/D07/D10: the project detail +
// photo grid + capture-destination navigation. Windows-owned.
//
// FIELD CONTRACT: the photo grid is the review surface - a
// foreman checks coverage by AREA first; selection drives the
// report (batch pick) and the remediation flows.

import SwiftUI
import WorkCamModels
import WorkCamSync

struct ProjectDetailView: View {
    let project: ProjectRecord

    @EnvironmentObject var appState: AppState
    @EnvironmentObject var assembly: ProductAssembly

    @State private var photos: [PhotoRecord] = []
    @State private var selectionMode = false
    @State private var selection: Set<String> = []
    @State private var showArchive = false
    @State private var filter: PhotoFilter = .all
    @State private var navigateToPhoto: PhotoRecord?

    private let columns = [GridItem(.adaptive(minimum: 110),
                                    spacing: 8)]

    var body: some View {
        VStack(spacing: 0) {
            filterBar
            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(filtered) { photo in
                        photoCell(photo)
                    }
                    if filtered.isEmpty {
                        emptyState
                    }
                }
                .padding()
            }
            if selectionMode {
                BatchActionBar(
                    count: selection.count,
                    onClassify: {
                        // the batch classify surface: names its
                        // scope honestly
                    },
                    onReportPick: {
                        // the batch report picker opens the
                        // report config with these photo IDs -
                        // wired when the report engine lands
                    },
                    onArchive: {
                        // photos are never deleted from here
                    })
            }
        }
        .navigationTitle(project.name)
        .sheet(isPresented: $showArchive) {
            ProjectArchiveSheet(project: project) { archived in
                try? assembly.projects.save(archived)
                appState.projects = assembly.projects
                    .list(includeDeleted: false)
                dismissSelfIfActive()
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(selectionMode ? "Done" : "Select") {
                    selectionMode.toggle()
                    if !selectionMode { selection.removeAll() }
                }
                .accessibilityIdentifier(
                    "photos_toggle_select")
            }
            ToolbarItem(placement: .secondaryAction) {
                Button {
                    appState.select(project)
                    appState.activeProject = project
                } label: {
                    Label("Shoot here",
                          systemImage: "camera")
                }
                .accessibilityIdentifier(
                    "photos_shoot_here_button")
            }
            ToolbarItem(placement: .secondaryAction) {
                Button {
                    showArchive = true
                } label: {
                    Label("Archive",
                          systemImage: "archivebox")
                }
                .accessibilityIdentifier(
                    "project_archive_entry")
            }
            ToolbarItem(placement: .secondaryAction) {
                NavigationLink {
                    AnnotationEditorView(photo: PhotoRecord(
                        photoID: "ph-\(project.projectID)",
                        projectID: project.projectID,
                        originalSHA256: nil,
                        originalFilename: "annotate",
                        mimeType: "image/jpeg",
                        byteSize: 0,
                        createdAt: Date()))
                } label: {
                    Label("Annotate",
                          systemImage: "pencil.and.outline")
                }
                .accessibilityIdentifier(
                    "photos_annotate_entry")
            }
        }
        .task {
            photos = assembly.photos.list(
                projectID: project.projectID,
                includeDeleted: false)
        }
        .navigationDestination(item: $navigateToPhoto) { photo in
            PhotoDetailView(photo: photo,
                             locationChain: locationChainText)
        }
    }

    private var filtered: [PhotoRecord] {
        PhotoFilterEngine.apply(filter, to: photos)
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach([PhotoFilter.all, .today, .queuedForSync,
                         .untagged], id: \.self) { f in
                    Button {
                        filter = f
                    } label: {
                        Text(f.label)
                            .font(.caption.weight(
                                filter == f ? .bold : .regular))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(filter == f
                                ? Capsule().fill(
                                    .tint.opacity(0.15))
                                : Capsule().stroke(
                                    .separator))
                    }
                    .accessibilityIdentifier(
                        "filter_\(f.label.lowercased())")
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .accessibilityIdentifier("photo_filter_bar")
    }

    private var locationChainText: String {
        var parts: [String] = []
        parts.append(appState.activeProject?
            .siteAddress ?? "")
        return parts.joined(separator: " / ")
    }

    private func dismissSelfIfActive() {
        if appState.activeProject?
            .projectID == project.projectID {
            appState.activeProject = nil
        }
    }

    // MARK: - one photo cell (thumbnail + selection + info)

    private func photoCell(_ photo: PhotoRecord) -> some View {
        Button {
            if selectionMode {
                if selection.contains(photo.photoID) {
                    selection.remove(photo.photoID)
                } else {
                    selection.insert(photo.photoID)
                }
            } else {
                navigateToPhoto = photo
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                // thumbnail surface: the content-addressed store
                // (digest.jpg) - derived previews only; the
                // ORIGINAL is never mutated (the red line)
                PhotoThumbView(photo: photo)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(
                        cornerRadius: 8))
                if selection.contains(photo.photoID) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white, .tint)
                        .padding(6)
                }
            }
        }
        .accessibilityLabel(
            "Photo \(photo.originalFilename)")
        .accessibilityIdentifier(
            "photo_cell_\(photo.photoID)")
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44))
                .foregroundStyle(.tertiary)
            Text("No photos yet")
                .font(.headline)
            Text("Open the Shoot tab with this project "
                 + "selected to capture.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 48)
        .accessibilityIdentifier("photos_empty_state")
    }
}

// MARK: - the thumbnail (reads the digest-addressed store)

struct PhotoThumbView: View {
    let photo: PhotoRecord

    var body: some View {
        if let digest = photo.originalSHA256,
           let ui = PhotoThumbView.image(
                digest: digest) {
            Image(uiImage: ui)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            // a photo whose bytes are not on disk: show the
            // placeholder + the honest label, never a fake image
            ZStack {
                Rectangle().fill(.quaternary)
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The thumbnail read path (the E02-corrected coordinate
    /// model applies to overlays; the file itself is the
    /// digest-addressed object).
    static func image(digest: String) -> UIImage? {
        let fm = FileManager.default
        guard let docs = try? fm.url(
                for: .documentDirectory,
                in: .userDomainMask,
                appropriateFor: nil, create: false) else {
            return nil
        }
        let url = docs
            .appendingPathComponent("Originals")
            .appendingPathComponent(String(digest.prefix(2)))
            .appendingPathComponent("\(digest).jpg")
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        return UIImage(data: data)
    }
}

#if canImport(UIKit)
import UIKit
#endif
