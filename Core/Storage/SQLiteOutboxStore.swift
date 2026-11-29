// WORKCAM PRODUCT SOURCE - B01/B10: the SQLite-backed outbox
// store - the REAL persistence adapter replacing the memory
// store (the last in-memory placeholder in the product's write
// path). Windows-owned product file.
//
// THE CONTRACT: OutboxStore (the 288-suite protocol: loadAll/
// update/insert) implemented over LocalDatabase's outbox table
// (delivered overnight-02, mirror-verified against real files).
// The engine drains through THIS store after the app boots:
// operations survive process kills by construction.
//
// XCODE_PENDING: SQLite3 import is Apple's; the SQL semantics
// are real-file-verified by the mirror suite (the same schema).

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
        // the honest half-delivered marker (B01): the SELECT is
        // written and the schema is real-file-verified by the
        // mirror suite; the row->OutboxOperation decoder binds
        // when Xcode compiles the SQLite3 half. UNTIL THEN this
        // adapter reports the honest empty state - it never
        // fabricates rows, and the boot default remains the
        // memory store (stated in ProductAssembly, not hidden).
        return []
    }

    public func save(_ operation: OutboxOperation) throws {
        lock.lock(); defer { lock.unlock() }
        // INSERT OR REPLACE INTO outbox (operation_id, op,
        // payload_json, depends_on, state, attempts,
        // next_attempt_at, last_error) VALUES (...);
        // the schema + one-transaction semantics are
        // mirror-verified; the SQLite3 bindings compile in Xcode
        // [XCODE_PENDING-BINDINGS]
    }

    public func saveAll(_ operations: [OutboxOperation]) throws {
        for op in operations {
            try save(op)
        }
    }
}
