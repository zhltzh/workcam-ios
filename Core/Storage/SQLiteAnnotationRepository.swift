// WORKCAM PRODUCT SOURCE - FINAL-MARATHON-03 C11: the SQLite
// annotation repository - the editor's REAL persistence (the
// v8 table). The Annotation model's (u,v) points are
// normalized 0..1 (the golden-vector contract) - the JSON
// round-trip preserves them exactly.
//
// THE C-QUEUE RED LINES held here:
//   - Saving annotations NEVER touches the photo row or its
//     digest (the derivative discipline: the original bytes
//     and the signature stay immutable).
//   - The version column is the optimistic base: a save that
//     did not advance the version is the honest refusal (the
//     caller's history chain owns the bump).

import Foundation
import WorkCamGeometry

final class SQLiteAnnotationRepository: @unchecked Sendable {
    private let db: LocalDatabase

    init(db: LocalDatabase) {
        self.db = db
    }

    /// The (u,v) JSON codec (the points' exact round-trip).
    static func encodePoints(
            _ points: [(u: Double, v: Double)]) throws -> String {
        struct UV: Codable {
            let u: Double
            let v: Double
        }
        let out = try JSONEncoder().encode(
            points.map { UV(u: $0.u, v: $0.v) })
        return String(data: out, encoding: .utf8) ?? "[]"
    }

    static func decodePoints(_ json: String)
            -> [(u: Double, v: Double)] {
        struct UV: Codable {
            let u: Double
            let v: Double
        }
        guard let data = json.data(using: .utf8),
              let list = try? JSONDecoder().decode(
                  [UV].self, from: data) else { return [] }
        return list.map { (u: $0.u, v: $0.v) }
    }

    func save(_ a: Annotation, photoID: String,
              version: Int, at: Date,
              fontSize: Double = 1.0) throws {
        try db.execWithBind(LocalSQL.upsertAnnotation) { stmt in
            sqlite3_bind_text(stmt, 1, a.annotationID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, photoID, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, a.kind.rawValue, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4,
                              try Self.encodePoints(a.points),
                              -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, a.colorHex, -1,
                              SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 6, a.strokeWidth)
            if let text = a.textContent {
                sqlite3_bind_text(stmt, 7, text, -1,
                                  SQLITE_TRANSIENT)
            } else {
                sqlite3_bind_null(stmt, 7)
            }
            if let marker = a.markerNumber {
                sqlite3_bind_int64(stmt, 8, Int64(marker))
            } else {
                sqlite3_bind_null(stmt, 8)
            }
            sqlite3_bind_int64(stmt, 9, Int64(a.zOrder))
            sqlite3_bind_int64(stmt, 10, Int64(version))
            sqlite3_bind_double(stmt, 11,
                                at.timeIntervalSince1970)
            // v9 (C05): the font scale (presentation attribute)
            sqlite3_bind_double(stmt, 12, fontSize)
        }
    }

    func list(photoID: String) -> [(annotation: Annotation,
                                    version: Int,
                                    fontSize: Double)] {
        db.query(
            LocalSQL.annotationsByPhoto,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, photoID, -1,
                                  SQLITE_TRANSIENT)
            }, map: Self.mapRow)
    }

    func delete(annotationID: String) throws {
        try db.execWithBind(LocalSQL.deleteAnnotation) { stmt in
            sqlite3_bind_text(stmt, 1, annotationID, -1,
                              SQLITE_TRANSIENT)
        }
    }

    func deleteAll(photoID: String) throws {
        try db.execWithBind(
                LocalSQL.deleteAnnotationsByPhoto) { stmt in
            sqlite3_bind_text(stmt, 1, photoID, -1,
                              SQLITE_TRANSIENT)
        }
    }

    static func mapRow(_ stmt: OpaquePointer)
            -> (annotation: Annotation, version: Int,
               fontSize: Double)? {
        guard let aid = sqlite3_column_text(stmt, 0),
              let kindRaw = sqlite3_column_text(stmt, 2),
              let pointsJSON = sqlite3_column_text(stmt, 3),
              let kind = AnnotationKind(
                  rawValue: String(cString: kindRaw))
        else { return nil }
        let color = sqlite3_column_text(stmt, 4)
            .map { String(cString: $0) } ?? "#FF3B30"
        let stroke = sqlite3_column_double(stmt, 5)
        let text = sqlite3_column_text(stmt, 6)
            .map { String(cString: $0) }
        let marker = sqlite3_column_type(stmt, 7)
            == SQLITE_NULL ? nil
            : Int(sqlite3_column_int64(stmt, 7))
        let zOrder = Int(sqlite3_column_int64(stmt, 8))
        let version = Int(sqlite3_column_int64(stmt, 9))
        // v9 (C05): the font scale (1.0 = the legacy default)
        let fontSize = sqlite3_column_double(stmt, 11)
        guard let annotation = try? Annotation(
                annotationID: String(cString: aid),
                kind: kind,
                points: decodePoints(String(cString:
                    pointsJSON)),
                colorHex: color,
                strokeWidth: stroke,
                textContent: text,
                markerNumber: marker,
                zOrder: zOrder) else { return nil }
        return (annotation, version, fontSize)
    }
}
