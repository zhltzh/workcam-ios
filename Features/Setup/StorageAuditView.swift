// WORKCAM PRODUCT SOURCE - UO-01 E06: the storage audit surface
// - the orphan-file report and the MANUAL quarantine. The math
// is WorkCamSync's OrphanFileAudit (Windows-verified 5/5); this
// view scans the digest-addressed store, classifies, reports,
// and moves ONLY on the explicit user action - never
// automatically (the red line: an unrecognized original is
// quarantined, NEVER deleted; the move is reversible by hand
// via the manifest).

import SwiftUI
import WorkCamSync

struct StorageAuditView: View {
    @EnvironmentObject var assembly: ProductAssembly
    @State private var verdict: OrphanFileAudit.Verdict?
    @State private var scanning = false
    @State private var quarantining = false
    @State private var message: String?

    var body: some View {
        List {
            Section {
                Button {
                    runScan()
                } label: {
                    if scanning {
                        HStack {
                            ProgressView()
                                .controlSize(.small)
                            Text("Scanning the store...")
                        }
                    } else {
                        Label("Scan Storage", systemImage: "magnifyingglass")
                    }
                }
                .disabled(scanning || quarantining)
                .accessibilityIdentifier("storage_audit_scan_button")
                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("storage_audit_message")
                }
            }
            if let v = verdict {
                Section("Findings") {
                    row("Referenced originals (healthy)",
                        "\(v.referencedCount)", healthy: true)
                    row("Orphan files (no row references them)",
                        "\(v.orphanDigests.count)",
                        healthy: v.orphanDigests.isEmpty)
                    row("Dangling references (rows claim missing files)",
                        "\(v.danglingReferences.count)",
                        healthy: v.danglingReferences.isEmpty)
                    row("Malformed names (untouched by the quarantine)",
                        "\(v.malformedNames.count)",
                        healthy: v.malformedNames.isEmpty)
                }
                if !v.orphanDigests.isEmpty {
                    Section {
                        Button(role: .destructive) {
                            quarantineNow()
                        } label: {
                            Label("Quarantine \(v.orphanDigests.count) "
                                  + "Orphan File(s)", systemImage: "archivebox")
                        }
                        .disabled(quarantining)
                        .accessibilityIdentifier(
                            "storage_audit_quarantine_button")
                    } footer: {
                        Text("Quarantine MOVES the orphans to a dated "
                             + "folder with a manifest - nothing is "
                             + "deleted, and the move is reversible "
                             + "by hand. Photos with database rows "
                             + "are never touched.")
                    }
                    Section("Orphan digests") {
                        ForEach(v.orphanDigests.prefix(20),
                                id: \.self) { digest in
                            Text(digest)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        if v.orphanDigests.count > 20 {
                            Text("+ \(v.orphanDigests.count - 20) more")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Storage Audit")
        .accessibilityIdentifier("storage_audit_screen")
    }

    private func row(_ label: String, _ value: String,
                     healthy: Bool) -> some View {
        HStack {
            Image(systemName: healthy
                    ? "checkmark.circle" : "exclamationmark.triangle")
                .foregroundStyle(healthy ? .green : .orange)
            Text(label)
            Spacer()
            Text(value)
                .font(.body.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    /// The digest-addressed store: Documents/Originals/<shard>/<digest>.jpg
    private func originalsRoot() -> URL? {
        FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("Originals",
                                           isDirectory: true)
    }

    private func runScan() {
        guard assembly.auditDatabase != nil else {
            message = "The production database is unavailable - " +
                "the audit cannot run (never an empty bill of " +
                "health)."
            return
        }
        guard let root = originalsRoot() else {
            message = "The documents directory is unavailable."
            return
        }
        scanning = true
        verdict = nil
        message = nil
        // the scan itself is IO - off the main thread
        Task.detached(priority: .userInitiated) {
            let onDisk = scanDigests(under: root)
            let refs = await MainActor.run {
                assembly.storageAuditDigests()
            }
            let v = OrphanFileAudit.classify(
                onDisk: onDisk,
                referenced: refs.referenced,
                claimingOnDisk: refs.claimingOnDisk)
            await MainActor.run {
                verdict = v
                scanning = false
                message = "Scan complete."
            }
        }
    }

    /// The recursive digest-name sweep (64-hex .jpg files).
    private func scanDigests(under root: URL) -> Set<String> {
        var out = Set<String>()
        let fm = FileManager.default
        guard let walker = fm.enumerator(
                at: root, includingPropertiesForKeys: nil) else {
            return out
        }
        for case let url as URL in walker {
            if url.pathExtension.lowercased() == "jpg" {
                let stem = url.deletingPathExtension()
                    .lastPathComponent
                out.insert(stem)
            }
        }
        return out
    }

    private func quarantineNow() {
        guard let v = verdict, let root = originalsRoot(),
              let docs = FileManager.default.urls(
                for: .documentDirectory, in: .userDomainMask).first
        else { return }
        quarantining = true
        let digests = v.orphanDigests
        Task.detached(priority: .userInitiated) {
            do {
                let rows = try OrphanFileAudit.quarantine(
                    orphanDigests: digests,
                    originalsRoot: root, base: docs)
                let moved = rows.filter(\.moved).count
                await MainActor.run {
                    quarantining = false
                    message = "\(moved) file(s) moved to the " +
                        "quarantine folder (manifest written). " +
                        "Nothing was deleted."
                    // re-scan to show the clean state
                    runScan()
                }
            } catch {
                await MainActor.run {
                    quarantining = false
                    message = "Quarantine failed: \(error). " +
                        "Nothing was moved on failure."
                }
            }
        }
    }
}
