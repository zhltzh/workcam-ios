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
    var onRestored: (() -> Void)? = nil

    @EnvironmentObject var assembly: ProductAssembly
    @State private var restoredMessage: String?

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
                row("Category",
                    photo.category.isEmpty
                        ? "Unclassified" : photo.category)
            }
            Section("Trust") {
                row("Original on device",
                    photo.hasOriginalOnDisk ? "Yes" : "No")
                row("Sync state",
                    photo.isBound
                        ? "Server confirmed"
                        : "Queued locally (not yet synced)")
            }
            Section {
                NavigationLink {
                    // G queue: the annotation editor on the REAL
                    // photo record (the fabricated-record entry
                    // was removed - A09)
                    AnnotationEditorView(photo: photo)
                } label: {
                    Label("Annotate",
                          systemImage: "pencil.and.outline")
                }
                .accessibilityIdentifier(
                    "photo_annotate_entry")
                NavigationLink {
                    // I04/I05 + J03: the nameplate flow's human
                    // confirmation - the only path into the
                    // searchable text store (the in-sheet Parse
                    // runs the verified NameplateFlow; the Vision
                    // candidates inject the same way)
                    OCRConfirmSheet(photo: photo)
                        .environmentObject(assembly)
                } label: {
                    Label("Confirm Text",
                          systemImage: "text.magnifyingglass")
                }
                .accessibilityIdentifier(
                    "photo_confirm_text_entry")
                if photo.state == "archived" {
                    Button {
                        var active = photo
                        active.state = "active"
                        do {
                            try assembly.photos.save(active)
                            restoredMessage =
                                "Restored to the main grid."
                            onRestored?()
                        } catch {
                            restoredMessage =
                                "Restore failed: \(error). "
                                + "The photo stays archived - "
                                + "nothing was lost."
                        }
                    } label: {
                        Label("Restore to Main Grid",
                              systemImage: "arrow.uturn.backward")
                    }
                    .accessibilityIdentifier(
                        "photo_restore_button")
                }
                if let msg = restoredMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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

// MARK: - the filter engine lives in the package now
// (WorkCamSync/PhotoFilter.swift): the pure logic the Windows
// suite executes; this file keeps the SwiftUI surfaces only.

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

// MARK: - B12: the batch classify sheet (a REAL write per photo)

/// Classify sets the category on every selected photo through
/// the REAL repository. The result row reports the exact
/// outcome - partial failures are surfaced, never silent.
struct BatchClassifySheet: View {
    let photoIDs: Set<String>
    let onApply: (String) -> (succeeded: Int, failed: Int)

    @Environment(\.dismiss) private var dismiss
    @State private var category = ""
    @State private var result: (succeeded: Int, failed: Int)?

    private let suggestions = [
        "Structural", "Electrical", "Mechanical",
        "Safety", "Progress", "Defect"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Set the category for "
                         + "\(photoIDs.count) selected "
                         + "photo\(photoIDs.count == 1 ? "" : "s").")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Section("Category") {
                    TextField("e.g. Structural", text: $category)
                        .accessibilityIdentifier(
                            "batch_classify_field")
                    ScrollView(.horizontal,
                               showsIndicators: false) {
                        HStack {
                            ForEach(suggestions, id: \.self) { s in
                                Button(s) { category = s }
                                    .buttonStyle(.bordered)
                                    .font(.caption)
                            }
                        }
                    }
                }
                Section {
                    Button("Apply to \(photoIDs.count)") {
                        let trimmed = category
                            .trimmingCharacters(
                                in: .whitespaces)
                        guard !trimmed.isEmpty else { return }
                        result = onApply(trimmed)
                    }
                    .disabled(category
                        .trimmingCharacters(
                            in: .whitespaces).isEmpty)
                    .accessibilityIdentifier(
                        "batch_classify_apply")
                    if let r = result {
                        // the HONEST result: both numbers, never
                        // a blanket "Done"
                        Text(r.failed == 0
                             ? "Updated \(r.succeeded) "
                               + "photo\(r.succeeded == 1 ? "" : "s")."
                             : "Updated \(r.succeeded), "
                               + "FAILED \(r.failed) - the "
                               + "failures were not applied.")
                            .font(.callout)
                            .foregroundStyle(
                                r.failed == 0 ? .green : .orange)
                            .accessibilityIdentifier(
                                "batch_classify_result")
                        Button("Done") { dismiss() }
                            .accessibilityIdentifier(
                                "batch_classify_done")
                    }
                }
            }
            .navigationTitle("Classify")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .accessibilityIdentifier("batch_classify_sheet")
    }
}

// MARK: - B14: the batch archive sheet (the lock, not a delete)

/// Archive flips each selected photo's state to 'archived'.
/// Nothing is deleted: the bytes stay, the row stays, the
/// Archived filter restores. The result is per-photo truth.
struct BatchArchiveSheet: View {
    let photoIDs: Set<String>
    let onApply: () -> (succeeded: Int, failed: Int)

    @Environment(\.dismiss) private var dismiss
    @State private var confirmed = false
    @State private var result: (succeeded: Int, failed: Int)?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "archivebox")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text("Archive \(photoIDs.count) "
                     + "photo\(photoIDs.count == 1 ? "" : "s")?")
                    .font(.headline)
                Text("Archived photos are hidden from the main "
                     + "grid and stay on this device. Restore "
                     + "them anytime from the Archived filter. "
                     + "Nothing is deleted.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                Toggle("I understand nothing is deleted",
                       isOn: $confirmed)
                    .padding(.horizontal)
                Button(role: .destructive) {
                    result = onApply()
                } label: {
                    Text("Archive \(photoIDs.count) Photo"
                         + "\(photoIDs.count == 1 ? "" : "s")")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!confirmed)
                .padding(.horizontal)
                if let r = result {
                    Text(r.failed == 0
                         ? "Archived \(r.succeeded). "
                           + "They are in the Archived filter now."
                         : "Archived \(r.succeeded), "
                           + "FAILED \(r.failed) - the failures "
                           + "stay visible in the grid.")
                        .font(.callout)
                        .foregroundStyle(
                            r.failed == 0 ? .green : .orange)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    Button("Done") { dismiss() }
                        .buttonStyle(.bordered)
                        .padding(.horizontal)
                }
                Spacer()
            }
            .navigationTitle("Archive Photos")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .accessibilityIdentifier("batch_archive_sheet")
    }
}
