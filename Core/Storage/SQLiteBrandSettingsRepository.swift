// WORKCAM PRODUCT SOURCE - ULTIMATE-OFFENSIVE-01 L13 (the D12
// residue): the branding settings' SQLite repository - the
// company name, the report-number prefix, and the logo's digest
// reference (the logo BYTES live in the digest-addressed store;
// only the reference rides the KV).

import Foundation

/// The closed branding vocabulary. Anything else a caller writes
/// is preserved by the KV but never read by the composer (the
/// keys the product consumes are named here, once).
enum BrandSettingKey: String, CaseIterable {
    case companyName = "company_name"
    case reportPrefix = "report_prefix"
    case logoDigest = "logo_digest"
}

final class SQLiteBrandSettingsRepository: @unchecked Sendable {
    private let db: LocalDatabase

    init(db: LocalDatabase) {
        self.db = db
    }

    func set(_ key: BrandSettingKey, _ value: String) throws {
        try db.execWithBind(LocalSQL.upsertBrandSetting) { stmt in
            sqlite3_bind_text(stmt, 1, key.rawValue, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, value, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 3, Date()
                                    .timeIntervalSince1970)
        }
    }

    func get(_ key: BrandSettingKey) -> String? {
        db.query(
            LocalSQL.brandValue,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, key.rawValue, -1,
                                  SQLITE_TRANSIENT)
            }, map: { stmt -> String? in
                sqlite3_column_text(stmt, 0).map {
                    String(cString: $0) }
            }).first ?? nil
    }

    /// All rows (the settings UI's listing surface).
    func all() -> [(key: String, value: String)] {
        db.query(
            LocalSQL.allBrandSettings,
            bind: { _ in }, map: { stmt in
                guard let k = sqlite3_column_text(stmt, 0),
                      let v = sqlite3_column_text(stmt, 1)
                else { return nil }
                return (key: String(cString: k),
                        value: String(cString: v))
            })
    }
}
