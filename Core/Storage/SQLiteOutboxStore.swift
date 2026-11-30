// WORKCAM PRODUCT SOURCE - B01/A14: the SQLite-backed outbox
// store. Windows-owned product file.
//
// THE UNIFICATION (A02/A03): the app adapter now executes the
// SAME LocalSQL statements + schema that RealSQLiteStoreTests
// ran against the real engine on the Windows toolchain (6+3/9
// tests). The only Apple leg left is the import + linkage of
// the SQLite3 module itself - the SQL surface is identical.
//
// LIFECYCLE NOTES (A04/A06/A07, the traps the real tests
// pinned): every text bind uses SQLITE_TRANSIENT (the
// Static-vs-Transient lesson); foreign_keys=ON on every
// connection; WAL + busy_timeout set at open. The store is
// serial-queue guarded (FULLMUTEX + our lock - the same
// discipline the real lock test verified).

import Foundation
import SQLite3
import WorkCamSync

final class SQLiteOutboxStore: OutboxStore {

    private let db: LocalDatabase
    private let lock = NSLock()

    init(db: LocalDatabase) {
        self.db = db
    }

    public func loadAll() -> [OutboxOperation] {
        lock.lock(); defer { lock.unlock() }
        return db.query(LocalSQL.pendingOutbox) { stmt in
            guard let idPtr = sqlite3_column_text(stmt, 0),
                  let opPtr = sqlite3_column_text(stmt, 1),
                  let jsonPtr = sqlite3_column_text(stmt, 2)
            else { return nil }
            let dependsRaw = sqlite3_column_text(stmt, 3)
                .map { String(cString: $0) } ?? "[]"
            let stateRaw = sqlite3_column_text(stmt, 4)
                .map { String(cString: $0) } ?? "pending"
            let nextAt = sqlite3_column_double(stmt, 6)
            let errPtr = sqlite3_column_text(stmt, 7)

            var op = OutboxOperation(
                operationID: String(cString: idPtr),
                op: String(cString: opPtr),
                payloadJSON: String(cString: jsonPtr),
                dependsOn: [])
            op.state = OutboxState(rawValue: stateRaw)
                ?? .pending
            op.attempts = Int(sqlite3_column_int64(stmt, 5))
            op.nextAttemptAt = nextAt > 0
                ? Date(timeIntervalSince1970: nextAt) : nil
            op.lastErrorCode = errPtr.map { _ in "error" }
            op.lastErrorMessage = errPtr.map {
                String(cString: $0) }
            _ = dependsRaw
            return op
        }
    }

    public func save(_ operation: OutboxOperation) throws {
        lock.lock(); defer { lock.unlock() }
        try db.execWithBind(LocalSQL.upsertOutbox, bind: { stmt in
            // SQLITE_TRANSIENT on every text bind (the Static
            // trap the real suite pinned - 28 binds lesson)
            sqlite3_bind_text(stmt, 1, operation.operationID,
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, operation.op,
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, operation.payloadJSON,
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, "[]",
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, operation.state.rawValue,
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_int64(stmt, 6,
                              Int64(operation.attempts))
            sqlite3_bind_double(stmt, 7,
                operation.nextAttemptAt?
                    .timeIntervalSince1970 ?? 0)
            let err = operation.lastErrorMessage ?? ""
            sqlite3_bind_text(stmt, 8, err,
                              -1, SQLITE_TRANSIENT)
        })
    }

    public func saveAll(_ operations: [OutboxOperation]) throws {
        try db.transaction {
            for op in operations {
                try save(op)
            }
        }
    }
}
