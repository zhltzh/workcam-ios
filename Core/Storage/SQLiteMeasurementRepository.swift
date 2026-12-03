// WORKCAM PRODUCT SOURCE - FINAL-MARATHON-03 G08/J10: the
// measurement records' SQLite repository - the measurement
// surface's REAL persistence and the report composer's data
// source. A record is (project, optional photo, label, display
// value, numeric meters, measured-at) - the numeric form enables
// future aggregation without re-parsing the display string.
//
// G-QUEUE RED LINES held here:
//   - a measurement row NEVER touches the photo row or its
//     digest (the evidence discipline applies to measurements
//     the same as annotations).
//   - the value_text is the display string WITH its unit - the
//     composer surfaces it verbatim; value_meters is optional
//     (an angle/slope record may carry no meters).

import Foundation

struct MeasurementRow: Equatable {
    let measurementID: String
    let projectID: String
    let photoID: String?
    let label: String
    let valueText: String
    let valueMeters: Double?
    let measuredAt: Date
}

final class SQLiteMeasurementRepository: @unchecked Sendable {
    private let db: LocalDatabase

    init(db: LocalDatabase) {
        self.db = db
    }

    func save(_ row: MeasurementRow) throws {
        try db.execWithBind(LocalSQL.upsertMeasurement) { stmt in
            sqlite3_bind_text(stmt, 1, row.measurementID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, row.projectID, -1,
                              SQLITE_TRANSIENT)
            if let photo = row.photoID {
                sqlite3_bind_text(stmt, 3, photo, -1,
                                  SQLITE_TRANSIENT)
            } else {
                sqlite3_bind_null(stmt, 3)
            }
            sqlite3_bind_text(stmt, 4, row.label, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, row.valueText, -1,
                              SQLITE_TRANSIENT)
            if let meters = row.valueMeters {
                sqlite3_bind_double(stmt, 6, meters)
            } else {
                sqlite3_bind_null(stmt, 6)
            }
            sqlite3_bind_double(stmt, 7,
                                row.measuredAt
                                    .timeIntervalSince1970)
            sqlite3_bind_double(stmt, 8, Date()
                                    .timeIntervalSince1970)
        }
    }

    func list(projectID: String) -> [MeasurementRow] {
        db.query(
            LocalSQL.measurementsByProject,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, projectID, -1,
                                  SQLITE_TRANSIENT)
            }, map: Self.mapRow)
    }

    static func mapRow(_ stmt: OpaquePointer)
            -> MeasurementRow? {
        guard let id = sqlite3_column_text(stmt, 0),
              let project = sqlite3_column_text(stmt, 1),
              let label = sqlite3_column_text(stmt, 3),
              let valueText = sqlite3_column_text(stmt, 4)
        else { return nil }
        let photo = sqlite3_column_type(stmt, 2) == SQLITE_NULL
            ? nil
            : sqlite3_column_text(stmt, 2).map {
                String(cString: $0) }
        let meters = sqlite3_column_type(stmt, 5) == SQLITE_NULL
            ? nil
            : sqlite3_column_double(stmt, 5)
        return MeasurementRow(
            measurementID: String(cString: id),
            projectID: String(cString: project),
            photoID: photo,
            label: String(cString: label),
            valueText: String(cString: valueText),
            valueMeters: meters,
            measuredAt: Date(timeIntervalSince1970:
                sqlite3_column_double(stmt, 6)))
    }
}
