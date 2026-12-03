// WORKCAM PRODUCT SOURCE - D06/D07/D10: the project detail +
// photo grid + capture-destination navigation. Windows-owned.
//
// FIELD CONTRACT: the photo grid is the review surface - a
// foreman checks coverage by AREA first; selection drives the
// report (batch pick) and the remediation flows.

import SwiftUI
import ImageIO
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
    @State private var showEdit = false
    @State private var showClassify = false
    @State private var showBatchArchive = false
    @State private var filter: PhotoFilter = .all
    @State private var navigateToPhoto: PhotoRecord?
    // B07: the keyset page - the grid loads pages, never the
    // whole project in one unbounded query
    @State private var oldestLoadedCreatedAt: Date?
    @State private var fullyLoaded = false

    private let columns = [GridItem(.adaptive(minimum: 110),
                                    spacing: 8)]

    var body: some View {
        VStack(spacing: 0) {
            if project.status == "archived" {
                // B04: the honest frozen banner - read-only browsing
                Label("Archived project - read only. Restore it "
                      + "from Jobs to capture or edit.",
                      systemImage: "lock")
                    .font(.caption)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(.orange.opacity(0.12))
                    .accessibilityIdentifier(
                        "project_archived_banner")
            }
            filterBar
            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(filtered) { photo in
                        photoCell(photo)
                    }
                    if filtered.isEmpty {
                        emptyState
                    } else if filter == .all && !fullyLoaded {
                        // B07: the next page loads on demand - the
                        // grid never issues an unbounded query
                        Button {
                            loadMorePhotos()
                        } label: {
                            Text("Load More")
                                .frame(maxWidth: .infinity,
                                       minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier(
                            "photos_load_more")
                    }
                }
                .padding()
            }
            if selectionMode {
                BatchActionBar(
                    count: selection.count,
                    onClassify: { showClassify = true },
                    onReportPick: {
                        // B13: hand the REAL selection to the
                        // report engine and route there
                        appState.pendingReportPhotoIDs = selection
                        appState.pendingReportProjectID =
                            project.projectID
                        appState.selectedTab = .report
                        selectionMode = false
                        selection.removeAll()
                    },
                    onArchive: { showBatchArchive = true })
            }
        }
        .navigationTitle(project.name)
        .sheet(isPresented: $showArchive) {
            ProjectArchiveSheet(project: project) { archived in
                // F11/B03: the archive syncs (the op enqueues with
                // the base revision); the status flip is local
                // FIRST - offline-first never waits
                try? appState.archiveProject(archived)
                dismissSelfIfActive()
            }
        }
        .sheet(isPresented: $showEdit) {
            // B01: the real edit - revision advances, the update
            // op rides the outbox with the base revision (the
            // server's CAS gate decides stale bases honestly)
            ProjectEditView(project: project) {
                appState.projects = assembly.projects
                    .list(includeDeleted: false)
                reloadPhotos()
            }
            .environmentObject(appState)
        }
        .sheet(isPresented: $showClassify) {
            // B12: a REAL repository write per selected photo;
            // partial failures surface, nothing is silent
            BatchClassifySheet(photoIDs: selection) { newCategory in
                var ok = 0
                var failed = 0
                for var photo in photos
                        where selection.contains(photo.photoID) {
                    photo.category = newCategory
                    do {
                        try assembly.photos.save(photo)
                        ok += 1
                    } catch {
                        failed += 1
                    }
                }
                reloadPhotos()
                return (ok, failed)
            }
        }
        .sheet(isPresented: $showBatchArchive) {
            // B14: state flips only - the bytes and the row stay
            BatchArchiveSheet(photoIDs: selection) {
                var ok = 0
                var failed = 0
                for var photo in photos
                        where selection.contains(photo.photoID) {
                    photo.state = "archived"
                    do {
                        try assembly.photos.save(photo)
                        ok += 1
                    } catch {
                        failed += 1
                    }
                }
                reloadPhotos()
                selectionMode = false
                selection.removeAll()
                return (ok, failed)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(selectionMode ? "Done" : "Select") {
                    selectionMode.toggle()
                    if !selectionMode { selection.removeAll() }
                }
                .disabled(project.status == "archived")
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
                .disabled(project.status == "archived")
                .accessibilityIdentifier(
                    "photos_shoot_here_button")
            }
            ToolbarItem(placement: .secondaryAction) {
                NavigationLink {
                    // G11: the remediation ledger for this project
                    IssueListView(project: project)
                        .environmentObject(assembly)
                } label: {
                    Label("Defects",
                          systemImage: "exclamationmark.bubble")
                }
                .accessibilityIdentifier(
                    "project_defects_entry")
            }
            ToolbarItem(placement: .secondaryAction) {
                Button {
                    showEdit = true
                } label: {
                    Label("Edit",
                          systemImage: "square.and.pencil")
                }
                .disabled(project.status == "archived")
                .accessibilityIdentifier(
                    "project_edit_entry")
            }
            ToolbarItem(placement: .secondaryAction) {
                Button {
                    showArchive = true
                } label: {
                    Label("Archive",
                          systemImage: "archivebox")
                }
                .disabled(project.status == "archived")
                .accessibilityIdentifier(
                    "project_archive_entry")
            }
        }
        .task {
            reloadPhotos()
        }
        .navigationDestination(item: $navigateToPhoto) { photo in
            PhotoDetailView(photo: photo,
                             locationChain: locationChain(for: photo),
                             onRestored: { reloadPhotos() })
        }
    }

    /// The paged first load (B07): the NEWEST page, keyset-based
    /// (no OFFSET, no unbounded query - the 10k-photo budget
    /// holds). A filter chip that needs the archived population
    /// falls back to the full read (the archive is small by
    /// nature; the ACTIVE grid is the hot path).
    private func reloadPhotos() {
        if filter == .archived {
            photos = assembly.photos.list(
                projectID: project.projectID,
                includeDeleted: true)
            fullyLoaded = true
        } else {
            photos = assembly.photos.page(
                projectID: project.projectID,
                before: .distantFuture,
                limit: Self.pageSize)
            oldestLoadedCreatedAt = photos.last?.createdAt
            fullyLoaded = photos.count < Self.pageSize
        }
    }

    /// B07: load one more page (created_at strictly before the
    /// oldest row we hold - the keyset contract, no offset
    /// drift). No-op when the project is exhausted.
    private func loadMorePhotos() {
        guard !fullyLoaded,
              let before = oldestLoadedCreatedAt else { return }
        let page = assembly.photos.page(
            projectID: project.projectID,
            before: before,
            limit: Self.pageSize)
        guard !page.isEmpty else {
            fullyLoaded = true
            return
        }
        let known = Set(photos.map(\.photoID))
        photos.append(contentsOf: page.filter {
            !known.contains($0.photoID) })
        oldestLoadedCreatedAt = photos.last?.createdAt
        fullyLoaded = page.count < Self.pageSize
    }

    private static let pageSize = 60

    /// B11: photo IDs that have an unconfirmed outbox
    /// operation - extracted from the REAL queue's payloads.
    private var pendingSyncIDs: Set<String> {
        var ids = Set<String>()
        for op in assembly.outbox.loadAll()
        where op.op == "photo_register"
              && op.state != .acknowledged {
            guard let data = op.payloadJSON
                    .data(using: .utf8),
                  let obj = try? JSONSerialization
                    .jsonObject(with: data) as? [String: Any],
                  let localID = obj["local_id"] as? String
            else { continue }
            ids.insert(localID)
        }
        return ids
    }

    private var filtered: [PhotoRecord] {
        PhotoFilterEngine.apply(filter, to: photos,
                                pendingSyncIDs: pendingSyncIDs)
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach([PhotoFilter.all, .today, .queuedForSync,
                         .untagged, .archived], id: \.self) { f in
                    Button {
                        filter = f
                        // the chip changed the population - reset
                        // the paging cursor for the new view
                        reloadPhotos()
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
        if let site = appState.activeProject?.siteAddress,
           !site.isEmpty {
            parts.append(site)
        }
        return parts.joined(separator: " / ")
    }

    private func locationChain(for photo: PhotoRecord) -> String {
        // B05/D13: the photo's OWN frozen location first (the
        // shutter-frozen hierarchy), the project site behind it
        var parts: [String] = []
        if !photo.locationPathDisplay.isEmpty {
            parts.append(photo.locationPathDisplay)
        }
        let site = locationChainText
        if !site.isEmpty { parts.append(site) }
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

/// B10: the thumbnail decode is OFF-MAIN and DOWNSAMPLED. The old
/// version did `Data(contentsOf:)` + `UIImage(data:)` on the MAIN
/// THREAD - full-file IO plus a full-resolution decode per cell,
/// the scroll-jank source at any real grid size. The new path:
///  1. a cheap header read (CGImageSourceCopyProperties, no pixel
///     decode) gets the source dimensions
///  2. ImageDecodeBudget (the E07 component, real product wiring)
///     decides the downsample cap from the DISPLAY target
///  3. CGImageSourceCreateThumbnailAtIndex decodes AT that size on
///     a background task; the main thread only receives the image
/// Three visible states: loading (spinner over the placeholder),
/// loaded, absent (the honest no-bytes-on-disk placeholder).
struct PhotoThumbView: View {
    let photo: PhotoRecord
    @State private var decoded: UIImage?

    /// The display target: a grid cell is ~100pt; @3x = 300px.
    /// The decode lands at that scale - never at 12MP.
    static let targetPixelSide = 300

    var body: some View {
        ZStack {
            if let decoded {
                Image(uiImage: decoded)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else if photo.originalSHA256 != nil {
                // B10 loading state: the digest exists, the decode
                // is in flight (or about to be)
                Rectangle().fill(.quaternary)
                ProgressView()
                    .controlSize(.small)
                    .accessibilityIdentifier(
                        "photo_thumb_loading_\(photo.photoID)")
            } else {
                // a photo whose bytes are not on disk: show the
                // placeholder + the honest label, never a fake image
                Rectangle().fill(.quaternary)
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: photo.photoID) {
            await decodeOffMain()
        }
    }

    private func decodeOffMain() async {
        guard let digest = photo.originalSHA256 else { return }
        let img = await Task.detached(priority: .userInitiated) {
            Self.decode(digest: digest)
        }.value
        if let img {
            decoded = img
        }
    }

    /// The synchronous decode path (header probe -> E07 budget
    /// decision -> downsampled thumbnail). Static so a regression
    /// test can call it directly.
    static func decode(digest: String) -> UIImage? {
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
        guard let src = CGImageSourceCreateWithURL(
                url as CFURL,
                [kCGImageSourceShouldCache: false] as CFDictionary)
        else {
            return nil          // the file is absent: honest miss
        }
        // 1. the cheap header probe (no pixel decode)
        guard let props = CGImageSourceCopyPropertiesAtIndex(
                src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int
        else {
            return nil          // not decodable: honest miss
        }
        // 2. the E07 budget decision from the display target
        let decision = ImageDecodeBudget().decide(
            sourceWidth: w, sourceHeight: h,
            targetWidth: targetPixelSide,
            targetHeight: targetPixelSide)
        // 3. the downsampled decode - the source pixels beyond the
        // target never materialize in memory
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize:
                decision.maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(
                src, 0, opts as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cg)
    }

    /// The legacy direct-read path, kept for the DEBUG diagnostics
    /// surface only (full-size, synchronous - never the grid).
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
