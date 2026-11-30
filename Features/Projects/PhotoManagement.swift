// WORKCAM PRODUCT SOURCE - D403/D405/D407/D408/D410: project
// archive, photo detail, filters, batch operations, and the
// batch report picker. Windows-owned product file.
//
// FIELD CONTRACT: everything reads the REAL repositories; empty
// states are honest; batch ops never fabricate results.

import SwiftUI
import WorkCamModels
import WorkCamSync

// MARK: - D403: project archive (the lock, not a delete)

/// Archive is a status flip (the data is never deleted - the D14
/// contract): archived projects stay readable, their photos stay
/// on disk, and unarchive is explicit.
struct ProjectArchiveSheet: View {
    let project: ProjectRecord
    let onArchive: (ProjectRecord) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var confirmed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "archivebox")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text("Archive \"\(project.name)\"?")
                    .font(.headline)
                Text("The project and all its photos stay on "
                     + "this device. Archived projects are "
                     + "hidden from the main list and can be "
                     + "restored at any time. Nothing is "
                     + "deleted.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                Button(role: .destructive) {
                    var archived = project
                    archived.status = "archived"
                    onArchive(archived)
                    dismiss()
                } label: {
                    Text("Archive Project")
                        .frame(maxWidth: .infinity,
                               minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!confirmed)
                .padding(.horizontal)

                Toggle("I understand nothing is deleted",
                       isOn: $confirmed)
                    .padding(.horizontal)
                Spacer()
            }
            .navigationTitle("Archive")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .accessibilityIdentifier("project_archive_sheet")
    }
}

// MARK: - D405: photo detail (the honest evidence view)

/// One photo's full page: the original, the capture context,
/// the per-claim trust rows, the location chain. Everything
/// from the real record.
struct PhotoDetailView: View {
    let photo: PhotoRecord
    let locationChain: String

    @EnvironmentObject var assembly: ProductAssembly

    var body: some View {
        List {
            Section {
                PhotoThumbView(photo: photo)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(
                        cornerRadius: 12))
                    .accessibilityIdentifier(
                        "photo_detail_image")
            }
            Section("Capture") {
                row("Filename", photo.originalFilename)
                row("Size", formatBytes(photo.byteSize))
                row("Captured",
                    photo.capturedAt.map {
                        Self.timeFormatter.string(from: $0)
                    } ?? "Unknown (device time - not verified)")
                row("Location",
                    locationChain.isEmpty
                        ? "None recorded"
                        : locationChain)
            }
            Section("Trust") {
                row("Original on device",
                    photo.hasOriginalOnDisk ? "Yes" : "No")
                row("Sync state",
                    photo.isBound
                        ? "Server confirmed"
                        : "Queued locally (not yet synced)")
            }
        }
        .navigationTitle("Photo")
        .accessibilityIdentifier("photo_detail_screen")
    }

    private func row(_ label: String, _ value: String)
            -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    private func formatBytes(_ n: Int) -> String {
        if n > 1024 * 1024 {
            return String(format: "%.1f MB",
                         Double(n) / 1_048_576)
        }
        if n > 1024 {
            return String(format: "%.1f KB",
                          Double(n) / 1024)
        }
        return "\(n) B"
    }
}

// MARK: - D407: the filter model (date + trust state)

/// The filter vocabulary - honest states only (no fabricated
/// categories). A filter that matches nothing shows the empty
/// state, never a fabricated row.
enum PhotoFilter: Hashable {
    case all
    case untagged
    case queuedForSync        // isBound == false
    case today               // capturedAt is today (device time)
    case withLocation

    var label: String {
        switch self {
        case .all: return "All"
        case .untagged: return "Untagged"
        case .queuedForSync: return "Queued"
        case .today: return "Today"
        case .withLocation: return "With Location"
        }
    }
}

enum PhotoFilterEngine {
    static func apply(_ filter: PhotoFilter,
                      to photos: [PhotoRecord],
                      now: Date = Date()) -> [PhotoRecord] {
        switch filter {
        case .all:
            return photos
        case .untagged:
            return photos.filter {
                $0.tags.isEmpty && $0.note.isEmpty }        case .queuedForSync:
            return photos.filter { !$0.isBound }
        case .today:
            let cal = Calendar.current
            return photos.filter { p in
                guard let t = p.capturedAt else { return false }
                return cal.isDate(t, inSameDayAs: now)
            }
        case .withLocation:
            return photos.filter { $0.capturedAt != nil }
        }
    }
}

// MARK: - D408: batch operations

/// The batch action bar that appears in selection mode.
/// Every action names what it does; nothing silently succeeds.
struct BatchActionBar: View {
    let count: Int
    let onClassify: () -> Void
    let onReportPick: () -> Void
    let onArchive: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            batchButton(icon: "tag",
                        label: "Classify") { onClassify() }
                .disabled(count == 0)
                .accessibilityIdentifier("batch_classify")

            Divider().frame(height: 28)

            batchButton(icon: "doc.richtext",
                        label: "Add to Report") {
                onReportPick()
            }
            .disabled(count == 0)
            .accessibilityIdentifier("batch_report_pick")

            Divider().frame(height: 28)

            batchButton(icon: "archivebox",
                        label: "Archive") { onArchive() }
            .disabled(count == 0)
            .accessibilityIdentifier("batch_archive")
        }
        .padding(.vertical, 6)
        .background(.thinMaterial)
        .accessibilityIdentifier("batch_action_bar")
    }

    private func batchButton(icon: String, label: String,
                             action: @escaping () -> Void)
            -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                Text(label).font(.caption2)
            }
            .frame(minWidth: 92, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
