// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-01 A02..A08: the
// cross-resource transaction journal + the startup recovery +
// the three storage audits. Windows-owned product source, REAL
// Windows execution.
//
// THE A01 AUDIT FINDING (the gap this closes): the file write
// (content-addressed, atomic on Apple) and the DB commit (one
// SQLite transaction, C16) had NOTHING spanning them - a crash
// between the two left an unreferenced file that recovery could
// not tell apart from historical debris. Directional reasoning
// ("files-first is the harmless direction") was the ONLY
// argument. Now there is a RECORD.
//
// THE STATE MACHINE (A02):
//   [start] --journal insert--> PENDING(file may be partial)
//   PENDING --file stored--> PENDING(file complete)
//   PENDING --db transaction{journal DELETE + photo row +
//            evidence + outbox op}--> COMMITTED(no journal row)
//   a crash anywhere BEFORE the transaction leaves a PENDING
//   journal row; the recovery classifies it (A04):
//     - photo row EXISTS  -> the transaction actually committed
//       (a defensive branch - the journal DELETE is INSIDE the
//       transaction, so this is unreachable by construction,
//       but recovery never assumes) -> delete the journal row
//       (idempotent completion)
//     - photo row ABSENT  -> INTERRUPTED: the file (if present)
//       is an interrupted capture's residue. THE RED LINE: it is
//       marked and REPORTED, never auto-deleted.
//
// THE JOURNAL'S OWN CRASH SAFETY: the journal INSERT is its own
// small committed transaction, so a crash either leaves the row
// durable or nothing at all - the worst case degenerates to the
// pre-v7 world, never worse.
//
// This file is FOUNDATION-ONLY (the package's platform policy):
// the SQLite-backed journal lives at the app layer
// (Core/Storage) over LocalDatabase; tests double it in memory
// AND drive the real engine through the C API directly.

import Foundation

// MARK: - the journal (A03)

public struct CaptureJournalEntry: Equatable, Sendable {
    public let photoID: String
    public let digest: String
    public let state: String          // pending | interrupted
    public let startedAt: Date

    public init(photoID: String, digest: String,
                state: String, startedAt: Date) {
        self.photoID = photoID
        self.digest = digest
        self.state = state
        self.startedAt = startedAt
    }
}

public protocol CaptureJournalStore: Sendable {
    /// Record the intent (its own committed transaction).
    func begin(photoID: String, digest: String, at: Date) throws
    /// Runs INSIDE the capture transaction - the journal row
    /// dies with the commit, atomically.
    func delete(photoID: String) throws
    func loadAll() -> [CaptureJournalEntry]
    /// Mark an interrupted entry (the recovery's classification).
    func markInterrupted(photoID: String) throws
}

// MARK: - the audit findings (A05/A06/A07)

public struct StorageAuditReport: Equatable, Sendable {
    /// Interrupted-capture residues (journal-classified).
    public var interruptedCaptures: [CaptureJournalEntry] = []
    /// Files on disk NO row references and NO journal covers -
    /// candidates for review. NEVER auto-deleted (the red line).
    public var orphanFileDigests: [String] = []
    /// Rows claiming on-disk bytes whose file is missing.
    public var danglingPhotoIDs: [String] = []
    /// Files whose recomputed digest mismatches the name/claim -
    /// corruption or tampering evidence.
    public var digestMismatches: [String] = []
    /// The audit's coverage (the numbers behind every verdict).
    public var filesChecked = 0
    public var rowsChecked = 0

    public init() {}

    public var isClean: Bool {
        interruptedCaptures.isEmpty && orphanFileDigests.isEmpty
            && danglingPhotoIDs.isEmpty
            && digestMismatches.isEmpty
    }
}

/// The recovery + audit engine. One run at startup: classify the
/// journal (A04), then audit the file<->DB frontier (A05/A06/A07).
/// PURE diagnostics + journal bookkeeping - it never deletes a
/// file, never rewrites a row, never fabricates a state.
public final class CaptureRecovery: @unchecked Sendable {

    private let journal: CaptureJournalStore
    private let referencedDigests: @Sendable () -> Set<String>
    private let photoRowExists: @Sendable (String) -> Bool
    private let forEachStoredFile:
        @Sendable (@escaping (String, Data) -> Void) -> Int
    private let now: @Sendable () -> Date

    public init(journal: CaptureJournalStore,
                referencedDigests: @escaping @Sendable () -> Set<String>,
                photoRowExists: @escaping @Sendable (String) -> Bool,
                forEachStoredFile: @escaping @Sendable (
                    @escaping (String, Data) -> Void) -> Int,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.journal = journal
        self.referencedDigests = referencedDigests
        self.photoRowExists = photoRowExists
        self.forEachStoredFile = forEachStoredFile
        self.now = now
    }

    // MARK: A04 - the idempotent journal recovery

    /// Classify every journal entry. Idempotent: a second run on
    /// the same state produces the same verdicts (a 'pending'
    /// row whose photo row exists resolves + deletes; an
    /// 'interrupted' row stays interrupted and is re-reported).
    @discardableResult
    public func recoverJournal() throws -> [CaptureJournalEntry] {
        var interrupted: [CaptureJournalEntry] = []
        for entry in journal.loadAll() {
            if photoRowExists(entry.photoID) {
                // defensive: the delete rides the capture
                // transaction, so a committed capture cannot hold
                // a journal row - but if the impossible happens,
                // the row resolves (idempotent completion)
                try journal.delete(photoID: entry.photoID)
            } else {
                // THE crash case: the capture never committed
                if entry.state == "pending" {
                    try journal.markInterrupted(
                        photoID: entry.photoID)
                }
                interrupted.append(entry)
            }
        }
        return interrupted
    }

    // MARK: A05/A06/A07 - the frontier audit

    /// The full audit. The digest check is the STRONGEST form:
    /// every stored file's bytes are re-hashed and compared to
    /// the content-addressed name's claim.
    public func audit(digestOf: @escaping (Data) -> String)
            -> StorageAuditReport {
        var report = StorageAuditReport()
        report.interruptedCaptures =
            (try? recoverJournal()) ?? []

        let referenced = referencedDigests()
        var seen = Set<String>()
        let covered = Set(report.interruptedCaptures
            .map(\.digest))

        report.filesChecked = forEachStoredFile {
            digest, bytes in
            seen.insert(digest)
            // A05: no row, no journal - an orphan CANDIDATE.
            // Reported, never deleted (the red line).
            if !referenced.contains(digest),
               !covered.contains(digest) {
                report.orphanFileDigests.append(digest)
            }
            // A07: the bytes re-hash against the name's claim
            if digestOf(bytes) != digest {
                report.digestMismatches.append(digest)
            }
        }
        // A06: rows claiming bytes whose file is absent
        report.rowsChecked = referenced.count
        for digest in referenced where !seen.contains(digest) {
            report.danglingPhotoIDs.append(digest)
        }
        return report
    }
}

// MARK: - the in-memory double (the package tests + the honest
// fallback when the app runs without the SQLite store)

public final class InMemoryCaptureJournal: CaptureJournalStore,
        @unchecked Sendable {
    private let lock = NSLock()
    private var rows: [String: CaptureJournalEntry] = [:]

    public init() {}

    public func begin(photoID: String, digest: String,
                      at: Date) throws {
        lock.lock(); defer { lock.unlock() }
        rows[photoID] = CaptureJournalEntry(
            photoID: photoID, digest: digest,
            state: "pending", startedAt: at)
    }

    public func delete(photoID: String) throws {
        lock.lock(); defer { lock.unlock() }
        rows.removeValue(forKey: photoID)
    }

    public func loadAll() -> [CaptureJournalEntry] {
        lock.lock(); defer { lock.unlock() }
        return rows.values
            .sorted { $0.startedAt < $1.startedAt }
    }

    public func markInterrupted(photoID: String) throws {
        lock.lock(); defer { lock.unlock() }
        guard let old = rows[photoID] else { return }
        rows[photoID] = CaptureJournalEntry(
            photoID: old.photoID, digest: old.digest,
            state: "interrupted", startedAt: old.startedAt)
    }
}
