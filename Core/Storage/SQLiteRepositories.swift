// WORKCAM PRODUCT SOURCE - C05..C12: the SQLite-backed
// repositories. Windows-owned product file.
//
// THE PERSISTENCE SWAP (the sheet's C-queue core): the app's
// repositories move from the memory doubles to the REAL
// SQLite store - the same LocalSQL + LocalSchema the Windows
// real-engine tests (RealSQLiteStoreTests 9/9) executed. The
// memory doubles stay as the explicit first-launch fallback
// (never a silent substitute).
//
// XCODE_PENDING: the import/link of SQLite3 in the app target
// compiles in Xcode. The SQL surface is real-file-verified.

import Foundation
import SQLite3
import WorkCamModels
import WorkCamSync

// MARK: - the SQLite project repository (C05)

final class SQLiteProjectRepository: ProjectRepository {
    private let db: LocalDatabase
    private let lock = NSLock()

    init(db: LocalDatabase) {
        self.db = db
    }

    func get(_ id: String) -> ProjectRecord? {
        lock.lock(); defer { lock.unlock() }
        return db.query(
            "SELECT * FROM projects WHERE project_id = ?;",
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, id, -1,
                                  SQLITE_TRANSIENT)
            }, map: { stmt in
                guard let pid = sqlite3_column_text(stmt, 0),
                      let name = sqlite3_column_text(stmt, 1)
                else { return nil }
                let desc = sqlite3_column_text(stmt, 2)
                    .map { String(cString: $0) } ?? ""
                let site = sqlite3_column_text(stmt, 3)
                    .map { String(cString: $0) } ?? ""
                let status = sqlite3_column_text(stmt, 4)
                    .map { String(cString: $0) } ?? "active"
                return LocalRowMappers.project(
                    id: String(cString: pid),
                    name: String(cString: name),
                    description: desc,
                    site: site,
                    status: status,
                    revision: sqlite3_column_int64(stmt, 5),
                    created: sqlite3_column_double(stmt, 6),
                    updated: sqlite3_column_double(stmt, 7))
            }).first
    }

    func list(includeDeleted: Bool) -> [ProjectRecord] {
        lock.lock(); defer { lock.unlock() }
        let sql = includeDeleted
            ? LocalSQL.listProjects
            : "SELECT project_id, name, description, "
              + "site_address, status, revision, created_at, "
              + "updated_at FROM projects "
              + "WHERE status = 'active' ORDER BY created_at;"
        return db.query(sql, map: { stmt in
            guard let pid = sqlite3_column_text(stmt, 0),
                  let name = sqlite3_column_text(stmt, 1)
            else { return nil }
            let desc = sqlite3_column_text(stmt, 2)
                .map { String(cString: $0) } ?? ""
            let site = sqlite3_column_text(stmt, 3)
                .map { String(cString: $0) } ?? ""
            let status = sqlite3_column_text(stmt, 4)
                .map { String(cString: $0) } ?? "active"
            return LocalRowMappers.project(
                id: String(cString: pid),
                name: String(cString: name),
                description: desc,
                site: site,
                status: status,
                revision: sqlite3_column_int64(stmt, 5),
                created: sqlite3_column_double(stmt, 6),
                updated: sqlite3_column_double(stmt, 7))
        })
    }

    func save(_ record: ProjectRecord) throws {
        lock.lock(); defer { lock.unlock() }
        // CAS discipline (the protocol's contract, enforced at
        // the SQL layer like the memory twin): advancing or
        // replaying the SAME revision writes; going BACK is a
        // typed refusal, never a silent overwrite. NOTE: the
        // check runs on the raw query (NOT self.get - NSLock is
        // non-recursive; this method already holds the lock).
        let existingRevision: Int? = db.query(
            "SELECT revision FROM projects "
            + "WHERE project_id = ? AND status != 'archived';",
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, record.projectID, -1,
                                  SQLITE_TRANSIENT)
            }, map: { stmt in
                Int(sqlite3_column_int64(stmt, 0))
            }).first
        if let existing = existingRevision {
            guard record.revision >= existing else {
                throw RepositoryError.staleRevision(
                    id: record.projectID,
                    have: record.revision,
                    need: existing)
            }
        }
        try db.execWithBind(LocalSQL.upsertProject) { stmt in
            sqlite3_bind_text(stmt, 1, record.projectID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, record.name, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, record.description, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, record.siteAddress, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, record.status, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_int64(stmt, 6,
                               Int64(record.revision))
            sqlite3_bind_double(stmt, 7,
                record.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 8,
                record.updatedAt.timeIntervalSince1970)
        }
    }

    func tombstone(_ id: String, at: Date) throws {
        // the project repo's archive IS the status flip (D403):
        // the row stays, history stays
        lock.lock(); defer { lock.unlock() }
        try db.execWithBind(
            "UPDATE projects SET status = 'archived', "
            + "updated_at = ? WHERE project_id = ?;") { stmt in
            sqlite3_bind_double(stmt, 1,
                                at.timeIntervalSince1970)
            sqlite3_bind_text(stmt, 2, id, -1, SQLITE_TRANSIENT)
        }
    }
}

// MARK: - the SQLite photo repository (C06)

final class SQLitePhotoRepository: PhotoRepository {
    private let db: LocalDatabase
    private let lock = NSLock()

    init(db: LocalDatabase) {
        self.db = db
    }

    func get(_ id: String) -> PhotoRecord? {
        lock.lock(); defer { lock.unlock() }
        return db.query(
            "SELECT * FROM photos WHERE photo_id = ?;",
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, id, -1,
                                  SQLITE_TRANSIENT)
            }, map: Self.mapRow).first
    }

    func list(projectID: String,
              includeDeleted: Bool) -> [PhotoRecord] {
        lock.lock(); defer { lock.unlock() }
        // B14: includeDeleted's real meaning - 'false' shows the
        // ACTIVE grid (archived rows stay in the file, excluded
        // here); 'true' shows everything (the audit view).
        let sql = includeDeleted
            ? LocalSQL.photosByProject
            : LocalSQL.photosByProjectInState
        return db.query(
            sql,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, projectID, -1,
                                  SQLITE_TRANSIENT)
                if !includeDeleted {
                    sqlite3_bind_text(stmt, 2, "active", -1,
                                      SQLITE_TRANSIENT)
                }
            }, map: Self.mapRow)
    }

    /// B07: one keyset page - the rows strictly BEFORE the given
    /// created_at, newest first, at most `limit` rows. The
    /// grid's incremental load uses this; an empty page means
    /// the project is exhausted.
    func page(projectID: String, before: Date,
              limit: Int) -> [PhotoRecord] {
        lock.lock(); defer { lock.unlock() }
        return db.query(
            LocalSQL.photosByProjectBefore,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, projectID, -1,
                                  SQLITE_TRANSIENT)
                sqlite3_bind_double(
                    stmt, 2, before.timeIntervalSince1970)
                sqlite3_bind_int64(stmt, 3, Int64(limit))
            }, map: Self.mapRow)
    }

    func save(_ record: PhotoRecord) throws {
        lock.lock(); defer { lock.unlock() }
        try db.execWithBind(LocalSQL.upsertPhoto) { stmt in
            sqlite3_bind_text(stmt, 1, record.photoID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, record.projectID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3,
                              record.originalSHA256 ?? "", -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, record.originalFilename,
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, record.mimeType, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_int64(stmt, 6,
                               Int64(record.byteSize))
            sqlite3_bind_double(stmt, 7,
                record.capturedAt?
                    .timeIntervalSince1970 ?? 0)
            sqlite3_bind_text(stmt, 8,
                LocalRowMappers.encodeTags(record.tags),
                -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 9, record.category, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 10, record.note, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_int64(stmt, 11,
                             record.hasOriginalOnDisk ? 1 : 0)
            sqlite3_bind_int64(stmt, 12,
                             record.isBound ? 1 : 0)
            sqlite3_bind_double(stmt, 13,
                record.createdAt.timeIntervalSince1970)
            sqlite3_bind_text(stmt, 14, record.state, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 15,
                              record.locationPathDisplay, -1,
                              SQLITE_TRANSIENT)
        }
    }

    func save(_ record: PhotoRecord) throws {
        lock.lock(); defer { lock.unlock() }
        try db.execWithBind(LocalSQL.upsertPhoto) { stmt in
            sqlite3_bind_text(stmt, 1, record.photoID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, record.projectID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3,
                              record.originalSHA256 ?? "", -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, record.originalFilename,
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, record.mimeType, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_int64(stmt, 6,
                               Int64(record.byteSize))
            sqlite3_bind_double(stmt, 7,
                record.capturedAt?
                    .timeIntervalSince1970 ?? 0)
            sqlite3_bind_text(stmt, 8, "[]", -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 9, record.category, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 10, record.note, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 11,
                             record.hasOriginalOnDisk ? 1 : 0)
            sqlite3_bind_int(stmt, 12,
                             record.isBound ? 1 : 0)
            sqlite3_bind_double(stmt, 13,
                record.createdAt.timeIntervalSince1970)
        }
    }

    func tombstone(_ id: String, at: Date) throws {
        // photos are tombstoned in the outbox (the server ledger
        // decides); the local row is not deleted
        throw LocalDBError.saveFailed(
            code: 0,
            sql: "photo tombstones ride the outbox; the local "
                 + "row is never hard-deleted here")
    }

    static func mapRow(_ stmt: OpaquePointer) -> PhotoRecord? {
        guard let pid = sqlite3_column_text(stmt, 0),
              let projID = sqlite3_column_text(stmt, 1),
              let fname = sqlite3_column_text(stmt, 3),
              let mime = sqlite3_column_text(stmt, 4)
        else { return nil }
        let sha = sqlite3_column_text(stmt, 2)
            .map { String(cString: $0) } ?? ""
        let tagsJSON = sqlite3_column_text(stmt, 7)
            .map { String(cString: $0) } ?? "[]"
        let category = sqlite3_column_text(stmt, 8)
            .map { String(cString: $0) } ?? ""
        let note = sqlite3_column_text(stmt, 9)
            .map { String(cString: $0) } ?? ""
        let state = sqlite3_column_text(stmt, 13)
            .map { String(cString: $0) } ?? "active"
        let locationDisplay = sqlite3_column_text(stmt, 14)
            .map { String(cString: $0) } ?? ""
        return LocalRowMappers.photo(
            id: String(cString: pid),
            projectID: String(cString: projID),
            sha: sha,
            filename: String(cString: fname),
            mime: String(cString: mime),
            size: sqlite3_column_int64(stmt, 5),
            captured: sqlite3_column_double(stmt, 6),
            onDisk: sqlite3_column_int64(stmt, 10),
            bound: sqlite3_column_int64(stmt, 11),
            created: sqlite3_column_double(stmt, 12),
            tagsJSON: tagsJSON,
            category: category,
            note: note,
            state: state,
            locationDisplay: locationDisplay)
    }
}

// MARK: - the SQLite evidence repository (C07)

/// The evidence metadata store: the signature record for one
/// photo (payload digest + DER + format + time). Saving evidence
/// and the photo record in ONE transaction is the caller's job
/// (CaptureSavePipeline).
final class SQLiteEvidenceRepository {
    private let db: LocalDatabase
    private let lock = NSLock()

    init(db: LocalDatabase) {
        self.db = db
    }

    func save(photoID: String, payloadSHA256: String,
              signatureDER: Data?, format: String,
              signedAt: Date) throws {
        lock.lock(); defer { lock.unlock() }
        try db.execWithBind(LocalSQL.upsertEvidence) { stmt in
            sqlite3_bind_text(stmt, 1, photoID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, payloadSHA256, -1,
                              SQLITE_TRANSIENT)
            if let sig = signatureDER {
                sig.withUnsafeBytes { raw in
                    _ = sqlite3_bind_blob(
                        stmt, 3, raw.baseAddress,
                        Int32(sig.count), SQLITE_TRANSIENT)
                }
            } else {
                sqlite3_bind_null(stmt, 3)
            }
            sqlite3_bind_text(stmt, 4, "ecdsa-p256-sha256", -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, format, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 6,
                               signedAt.timeIntervalSince1970)
        }
    }

    func evidence(for photoID: String) -> (payloadSHA256: String,
                                             format: String)? {
        lock.lock(); defer { lock.unlock() }
        return db.query(
            LocalSQL.evidenceForPhoto,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, photoID, -1,
                                  SQLITE_TRANSIENT)
            }, map: { stmt in
                guard let sha = sqlite3_column_text(stmt, 0),
                      let fmt = sqlite3_column_text(stmt, 2)
                else { return nil }
                return (String(cString: sha),
                         String(cString: fmt))
            }).first
    }
}

// MARK: - the SQLite cursor store (C14)

final class SQLiteCursorStore {
    private let db: LocalDatabase
    private let lock = NSLock()

    init(db: LocalDatabase) {
        self.db = db
    }

    func position(ownerID: String, entityType: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        return db.query(
            LocalSQL.cursor,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, ownerID, -1,
                                  SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 2, entityType, -1,
                                  SQLITE_TRANSIENT)
            }, map: { stmt in
                Int(sqlite3_column_int64(stmt, 0))
            }).first ?? 0
    }

    func advance(ownerID: String, entityType: String,
                  to position: Int) throws {
        lock.lock(); defer { lock.unlock() }
        try db.execWithBind(LocalSQL.upsertCursor) { stmt in
            sqlite3_bind_text(stmt, 1, ownerID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, entityType, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_int64(stmt, 3, Int64(position))
        }
    }
}

// MARK: - the SQLite issue repository (G10/G11)

/// The defects' local store. The issues table IS the remediation
/// ledger: create lands here FIRST (offline-first), the outbox op
/// syncs later; state moves through the schema-checked vocabulary
/// (open/in_progress/resolved/closed - closed is terminal).
final class SQLiteIssueRepository: @unchecked Sendable {
    private let db: LocalDatabase
    private let lock = NSLock()

    init(db: LocalDatabase) {
        self.db = db
    }

    func save(_ record: IssueRecord) throws {
        lock.lock(); defer { lock.unlock() }
        try db.execWithBind(LocalSQL.upsertIssue) { stmt in
            sqlite3_bind_text(stmt, 1, record.issueID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, record.projectID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, record.title, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, record.severity, -1,
                              SQLITE_TRANSIENT)
            // G11: the REAL ownership - the editor's assignee and
            // due date ride the write (the hardcoded empty/0 era
            // ends; nil date binds NULL, never epoch)
            sqlite3_bind_text(stmt, 5, record.assignee, -1,
                              SQLITE_TRANSIENT)
            if let due = record.dueDate {
                sqlite3_bind_double(stmt, 6,
                    due.timeIntervalSince1970)
            } else {
                sqlite3_bind_null(stmt, 6)
            }
            sqlite3_bind_text(stmt, 7, record.remediationNote,
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 8, record.status.rawValue,
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 9,
                record.createdAt.timeIntervalSince1970)
            sqlite3_bind_int64(stmt, 10, Int64(record.revision))
        }
    }

    func list(projectID: String) -> [IssueRecord] {
        lock.lock(); defer { lock.unlock() }
        return db.query(
            LocalSQL.issuesByProject,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, projectID, -1,
                                  SQLITE_TRANSIENT)
            }, map: Self.mapRow)
    }

    func get(_ issueID: String) -> IssueRecord? {
        lock.lock(); defer { lock.unlock() }
        return db.query(
            LocalSQL.issueByID,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, issueID, -1,
                                  SQLITE_TRANSIENT)
            }, map: Self.mapRow).first
    }

    static func mapRow(_ stmt: OpaquePointer) -> IssueRecord? {
        guard let iid = sqlite3_column_text(stmt, 0),
              let projID = sqlite3_column_text(stmt, 1),
              let title = sqlite3_column_text(stmt, 2)
        else { return nil }
        let severity = sqlite3_column_text(stmt, 3)
            .map { String(cString: $0) } ?? "medium"
        // G11: the ownership columns (4=assignee, 5=due_date;
        // NULL or epoch-0 maps to the honest nil)
        let assignee = sqlite3_column_text(stmt, 4)
            .map { String(cString: $0) } ?? ""
        let dueRaw = sqlite3_column_double(stmt, 5)
        let dueDate = sqlite3_column_type(stmt, 5)
                == SQLITE_NULL || dueRaw <= 0
            ? nil : Date(timeIntervalSince1970: dueRaw)
        let note = sqlite3_column_text(stmt, 6)
            .map { String(cString: $0) } ?? ""
        let stateRaw = sqlite3_column_text(stmt, 7)
            .map { String(cString: $0) } ?? "open"
        return IssueRecord(
            issueID: String(cString: iid),
            projectID: String(cString: projID),
            title: String(cString: title),
            severity: severity,
            status: IssueRecord.Status(rawValue: stateRaw)
                ?? .open,
            remediationNote: note,
            assignee: assignee,
            dueDate: dueDate,
            revision: Int(sqlite3_column_int64(stmt, 9)),
            createdAt: Date(timeIntervalSince1970:
                sqlite3_column_double(stmt, 8)))
    }
}

// MARK: - the SQLite confirmed-text repository (I05/I06)

/// The human-confirmed OCR text store. THE RED LINE (the
/// OCRContract 9-test suite): unconfirmed OCR text NEVER enters
/// this table - only the explicit human confirmation writes here,
/// and only rows here are searchable. The normalization is the
/// search key: casefold + whitespace collapse (the same function
/// the OCRContract's normalization test pins).
final class SQLiteConfirmedTextRepository: @unchecked Sendable {
    private let db: LocalDatabase
    private let lock = NSLock()

    init(db: LocalDatabase) {
        self.db = db
    }

    /// The normalization both the WRITE and the SEARCH use - one
    /// function, two call sites, zero drift.
    static func normalize(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .lowercased()
    }

    func confirm(photoID: String, kind: String, text: String,
                 confirmedBy: String, at: Date) throws {
        lock.lock(); defer { lock.unlock() }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            throw RepositoryError.notFound(id:
                "empty confirmed text for \(photoID)")
        }
        try db.execWithBind(LocalSQL.upsertConfirmedText) {
            stmt in
            sqlite3_bind_text(stmt, 1, photoID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, kind, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, trimmed, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, Self.normalize(trimmed),
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, confirmedBy, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 6,
                at.timeIntervalSince1970)
        }
    }

    /// The offline search (I06): every confirmed row matching the
    /// normalized query. Unconfirmed OCR never matches - it is
    /// not in this table at all.
    func search(_ raw: String) -> [ConfirmedTextRow] {
        lock.lock(); defer { lock.unlock() }
        let key = "%" + Self.normalize(raw) + "%"
        return db.query(
            LocalSQL.searchConfirmedText,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, key, -1,
                                  SQLITE_TRANSIENT)
            }, map: Self.mapRow)
    }

    func rows(forPhoto photoID: String) -> [ConfirmedTextRow] {
        lock.lock(); defer { lock.unlock() }
        return db.query(
            LocalSQL.confirmedTextByPhoto,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, photoID, -1,
                                  SQLITE_TRANSIENT)
            }, map: Self.mapRow)
    }

    static func mapRow(_ stmt: OpaquePointer)
            -> ConfirmedTextRow? {
        guard let pid = sqlite3_column_text(stmt, 0),
              let kind = sqlite3_column_text(stmt, 1),
              let text = sqlite3_column_text(stmt, 2),
              let by = sqlite3_column_text(stmt, 3)
        else { return nil }
        return ConfirmedTextRow(
            photoID: String(cString: pid),
            fieldKind: String(cString: kind),
            text: String(cString: text),
            confirmedBy: String(cString: by),
            confirmedAt: Date(timeIntervalSince1970:
                sqlite3_column_double(stmt, 4)))
    }
}

/// One confirmed row (the search result shape - verified text,
/// never an OCR guess).
struct ConfirmedTextRow: Equatable, Sendable {
    let photoID: String
    let fieldKind: String
    let text: String
    let confirmedBy: String
    let confirmedAt: Date
}

// MARK: - the SQLite capture journal (BREAKTHROUGH-01 A03, v7)

/// The cross-resource transaction journal over the real engine.
/// begin() is its own committed transaction (crash-durable by
/// SQLite); delete() is called INSIDE CaptureCoordinator's
/// capture transaction so the row dies atomically with the
/// photo/evidence/outbox commit.
final class SQLiteCaptureJournal: CaptureJournalStore,
        @unchecked Sendable {
    private let db: LocalDatabase

    init(db: LocalDatabase) {
        self.db = db
    }

    /// Single-statement auto-commit: crash-durable by SQLite's
    /// own per-statement atomicity (no explicit transaction - a
    /// nested BEGIN here would invert the lock order against
    /// delete()'s IN-TRANSACTION path; the capture pipeline is
    /// serial, and SQLite's single-statement atomicity is the
    /// whole durability argument).
    func begin(photoID: String, digest: String,
               at: Date) throws {
        try db.exec("""
        INSERT OR REPLACE INTO capture_journal
        (photo_id, digest, state, started_at)
        VALUES (?,?,'pending',?);
        """, bind: { stmt in
            sqlite3_bind_text(stmt, 1, photoID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, digest, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 3,
                at.timeIntervalSince1970)
        })
    }

    /// Called INSIDE the capture transaction (the row dies with
    /// the commit, atomically). Single statement - no lock held
    /// across the caller's transaction.
    func delete(photoID: String) throws {
        try db.exec("""
        DELETE FROM capture_journal WHERE photo_id = ?;
        """, bind: { stmt in
            sqlite3_bind_text(stmt, 1, photoID, -1,
                              SQLITE_TRANSIENT)
        })
    }

    func loadAll() -> [CaptureJournalEntry] {
        db.query("""
        SELECT photo_id, digest, state, started_at
        FROM capture_journal ORDER BY started_at;
        """, bind: { _ in }, map: { stmt in
            CaptureJournalEntry(
                photoID: String(cString:
                    sqlite3_column_text(stmt, 0)!),
                digest: String(cString:
                    sqlite3_column_text(stmt, 1)!),
                state: String(cString:
                    sqlite3_column_text(stmt, 2)!),
                startedAt: Date(timeIntervalSince1970:
                    sqlite3_column_double(stmt, 3)))
        })
    }

    func markInterrupted(photoID: String) throws {
        try db.exec("""
        UPDATE capture_journal SET state = 'interrupted'
        WHERE photo_id = ?;
        """, bind: { stmt in
            sqlite3_bind_text(stmt, 1, photoID, -1,
                              SQLITE_TRANSIENT)
        })
    }
}

// MARK: - the SQLite issue-photo-link repository (G12/G13)

/// The remediation roles (before/progress/after) on the local
/// ledger - the offline half of the server's issue_photo_link /
/// unlink ops (the photo_role_conflict CAS gate).
final class SQLiteIssuePhotoLinkRepository: @unchecked Sendable {
    private let db: LocalDatabase
    private let lock = NSLock()

    init(db: LocalDatabase) {
        self.db = db
    }

    func link(issueID: String, photoID: String, role: String,
              at: Date) throws {
        lock.lock(); defer { lock.unlock() }
        try db.execWithBind(LocalSQL.linkIssuePhoto) { stmt in
            sqlite3_bind_text(stmt, 1, issueID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, photoID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, role, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 4,
                at.timeIntervalSince1970)
        }
    }

    func unlink(issueID: String, photoID: String, role: String)
            throws {
        lock.lock(); defer { lock.unlock() }
        try db.execWithBind(LocalSQL.unlinkIssuePhoto) { stmt in
            sqlite3_bind_text(stmt, 1, issueID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, photoID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, role, -1,
                              SQLITE_TRANSIENT)
        }
    }

    func links(issueID: String) -> [IssuePhotoLinkRow] {
        lock.lock(); defer { lock.unlock() }
        return db.query(
            LocalSQL.photoLinksByIssue,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, issueID, -1,
                                  SQLITE_TRANSIENT)
            }, map: Self.mapRow)
    }

    static func mapRow(_ stmt: OpaquePointer)
            -> IssuePhotoLinkRow? {
        guard let iid = sqlite3_column_text(stmt, 0),
              let pid = sqlite3_column_text(stmt, 1),
              let role = sqlite3_column_text(stmt, 2)
        else { return nil }
        return IssuePhotoLinkRow(
            issueID: String(cString: iid),
            photoID: String(cString: pid),
            role: String(cString: role),
            linkedAt: Date(timeIntervalSince1970:
                sqlite3_column_double(stmt, 3)))
    }
}

/// One role link (the before/after compare's data shape).
struct IssuePhotoLinkRow: Equatable, Sendable {
    let issueID: String
    let photoID: String
    let role: String            // before | progress | after
    let linkedAt: Date
}

// MARK: - the SQLite ID map (C15)

final class SQLiteIDMapStore {
    private let db: LocalDatabase
    private let lock = NSLock()

    init(db: LocalDatabase) {
        self.db = db
    }

    func mapLocal(_ localID: String, toServer serverID: String,
                  entityType: String) throws {
        lock.lock(); defer { lock.unlock() }
        try db.execWithBind(LocalSQL.mapIDs) { stmt in
            sqlite3_bind_text(stmt, 1, entityType, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, localID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, serverID, -1,
                              SQLITE_TRANSIENT)
        }
    }

    func serverID(forLocal localID: String,
                   entityType: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return db.query(
            LocalSQL.serverIDForLocal,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, entityType, -1,
                                  SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 2, localID, -1,
                                  SQLITE_TRANSIENT)
            }, map: { stmt in
                guard let sid = sqlite3_column_text(stmt, 0)
                else { return nil }
                return String(cString: sid)
            }).first
    }
}
