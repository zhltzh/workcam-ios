// WORKCAM PRODUCT SOURCE - F13: the conflict queue surface.
// Windows-owned product file.
//
// THE DECISION CONTRACT (WorkCamSync/ConflictResolution - the
// 7-test suite): only a conflicted op may be resolved; keepLocal
// resubmits the LOCAL payload stamped with the server's current
// revision (the honest CAS base); takeServer acknowledges WITHOUT
// deleting the local edit (the op + payload stay as the audit
// record); deferred keeps the op parked (it never decays to
// pending on its own). Every path re-enters the server's revision
// gate - a stale decision produces a NEW conflict, never a silent
// overwrite.

import SwiftUI
import WorkCamModels
import WorkCamSync

/// The queue of conflicted outbox operations with the three
/// user decisions wired to the REAL resolution engine. Empty is
/// honest ("no conflicts"); every action names its consequence.
struct ConflictQueueView: View {
    @EnvironmentObject var assembly: ProductAssembly

    @State private var conflicts: [OutboxOperation] = []
    @State private var resultMessage: String?
    @State private var editingMerge: OutboxOperation?
    @State private var mergeJSON = ""

    var body: some View {
        List {
            if conflicts.isEmpty {
                Section {
                    Label("No conflicts.", systemImage: "checkmark")
                        .foregroundStyle(.green)
                    Text("Conflicts appear here when the server "
                         + "rejects an edit because the project "
                         + "changed since your last sync. You "
                         + "decide what wins - nothing is ever "
                         + "overwritten silently.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("conflict_queue_empty")
            } else {
                ForEach(conflicts, id: \.operationID) { op in
                    conflictRow(op)
                }
                .onDelete { _ in
                    // deferred: the ops STAY parked - the swipe
                    // just closes the view, never drops the data
                }
            }
            if let m = resultMessage {
                Section {
                    Text(m)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier(
                            "conflict_action_result")
                }
            }
        }
        .navigationTitle("Conflicts")
        .task { reload() }
        .refreshable { reload() }
        .sheet(item: $editingMerge) { op in
            mergeSheet(op)
        }
        .accessibilityIdentifier("conflict_queue_screen")
    }

    private func reload() {
        conflicts = assembly.outbox.loadAll()
            .filter { $0.state == .conflict }
            .sorted { $0.operationID < $1.operationID }
        if conflicts.isEmpty { resultMessage = nil }
    }

    @ViewBuilder
    private func conflictRow(_ op: OutboxOperation) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(op.op)
                    .font(.body.weight(.semibold))
                Text("Operation \(op.operationID)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let why = op.lastErrorMessage {
                    Text(why)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                // the payload the user is deciding about (the
                // LOCAL edit - shown verbatim, never hidden)
                Text(op.payloadJSON)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .accessibilityIdentifier(
                        "conflict_payload_\(op.operationID)")
            }
            // THE three decisions (F13) - each names its exact
            // consequence; the engine refuses the rest
            HStack(spacing: 8) {
                Button {
                    resolve(op, decision: .keepLocal)
                } label: {
                    Text("Keep Mine")
                        .frame(maxWidth: .infinity,
                               minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier(
                    "conflict_keep_local_\(op.operationID)")

                Button {
                    resolve(op, decision: .takeServer)
                } label: {
                    Text("Use Server's")
                        .frame(maxWidth: .infinity,
                               minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier(
                    "conflict_take_server_\(op.operationID)")

                Button {
                    editingMerge = op
                    mergeJSON = op.payloadJSON
                } label: {
                    Text("Merge")
                        .frame(maxWidth: .infinity,
                               minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier(
                    "conflict_manual_merge_\(op.operationID)")
            }
            .padding(.top, 4)
        }
    }

    private func resolve(_ op: OutboxOperation,
                         decision: ConflictDecision,
                         mergedPayload: String? = nil) {
        do {
            try assembly.outbox.resolveConflict(
                operationID: op.operationID,
                decision: decision,
                serverRevision: Self.serverRevision(from: op),
                mergedPayloadJSON: mergedPayload)
            resultMessage = "\(op.operationID): "
                + "\(decision.label) applied. "
                + decision.consequence
            reload()
        } catch let e as ConflictResolutionError {
            resultMessage = "Not applied - \(e.honestText)"
        } catch {
            resultMessage = "Not applied - \(error)"
        }
    }

    /// The server's current revision rides the receipt's error
    /// detail (the ConflictDetail vocabulary); absent = nil and
    /// keepLocal refuses honestly (missingServerRevision).
    static func serverRevision(from op: OutboxOperation) -> Int? {
        guard let msg = op.lastErrorMessage else { return nil }
        // the receipt line carries "current_revision=N"
        guard let range = msg.range(
                of: "current_revision=") else { return nil }
        let tail = msg[range.upperBound...]
        let digits = tail.prefix { $0.isNumber }
        return Int(digits)
    }

    // MARK: - the manual-merge sheet (the user authors the
    // payload; the engine NEVER fabricates one)

    private func mergeSheet(_ op: OutboxOperation) -> some View {
        NavigationStack {
            Form {
                Section {
                    Text("Edit the merged payload. This is what "
                         + "the server will receive as your "
                         + "next submission - nothing else "
                         + "changes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("Merged JSON") {
                    TextEditor(text: $mergeJSON)
                        .font(.system(size: 12,
                                      design: .monospaced))
                        .frame(minHeight: 160)
                        .accessibilityIdentifier(
                            "conflict_merge_editor")
                }
            }
            .navigationTitle("Manual Merge")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { editingMerge = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Submit Merge") {
                        resolve(op, decision: .manualMerge,
                                mergedPayload: mergeJSON)
                        editingMerge = nil
                    }
                    .accessibilityIdentifier(
                        "conflict_merge_submit")
                }
            }
        }
        .accessibilityIdentifier("conflict_merge_sheet")
    }
}

// MARK: - the decision vocabulary surfaced honestly

extension ConflictDecision {
    var label: String {
        switch self {
        case .keepLocal: return "Keep Mine"
        case .takeServer: return "Use Server's"
        case .manualMerge: return "Manual Merge"
        case .deferred: return "Decide Later"
        }
    }

    /// The per-decision consequence copy (the honest vocabulary,
    /// never a blanket Done).
    var consequence: String {
        switch self {
        case .keepLocal:
            return "Your version resubmits with the server's "
                + "current revision as the base."
        case .takeServer:
            return "The server's version stands. Your local edit "
                + "stays on this device as the audit record."
        case .manualMerge:
            return "Your merged payload resubmits under the same "
                + "operation id."
        case .deferred:
            return "The operation stays parked in the conflict "
                + "queue."
        }
    }
}

extension ConflictResolutionError {
    var honestText: String {
        switch self {
        case .missingServerRevision:
            return "the server did not report its current "
                + "revision - resubmitting blind is unsafe, so "
                + "the conflict stays"
        case .missingMergedPayload:
            return "a merge needs YOUR edited payload"
        case .notInConflict(let id):
            return "\(id) is no longer in conflict"
        }
    }
}

