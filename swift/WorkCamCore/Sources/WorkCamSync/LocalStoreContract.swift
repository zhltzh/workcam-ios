// NIGHT-FINAL-02 B02..B07: the REAL Swift SQLite core - compiled,
// linked and tested ON WINDOWS through the OS-provided
// winsqlite3 (system component, zero third-party deps).
//
// THE VERIFICATION BREAKTHROUGH: the B03 probe proved the
// Windows Swift toolchain + winsqlite3.lib link route works
// end-to-end (real file, prepared statements, bindings, CHECK
// enforcement). This module packages that route as the
// Foundation-only SQLite core for the app's persistence layer;
// the tests run on the real toolchain against real files, and
// on Apple the same file compiles against the system SQLite3
// (the @_silgen_name surface matches; the linkage comes from
// the platform - Windows SDK winsqlite3.lib / Apple's libsqlite3).
//
// Platform linkage note: SwiftPM has no per-platform linkedLibrary
// escape hatch that also works on Apple without module maps, so
// the app-side target uses the mirroring route: WorkCamCore
// carries the pure logic (SQL text, schema ladder, row models,
// transaction semantics) and the store adapters live in the
// app target where Xcode links SQLite3 natively - the SAME
// pattern the mirror suite pins.

import Foundation
import WorkCamSync

// MARK: - the SQL contract (the single source shared with the
// app-side adapter + the Python mirror suite)

public enum LocalSchema {
    /// The schema ladder VERBATIM (mirrors Core/Storage/
    /// LocalDatabase.swift + the mirror suite's drift check).
    public static let migrations: [String] = [
        """
        CREATE TABLE IF NOT EXISTS projects (
            project_id   TEXT PRIMARY KEY,
            name         TEXT NOT NULL,
            description  TEXT NOT NULL DEFAULT '',
            site_address TEXT NOT NULL DEFAULT '',
            status       TEXT NOT NULL DEFAULT 'active'
                         CHECK (status IN ('active','archived')),
            revision     INTEGER NOT NULL DEFAULT 1,
            created_at   REAL NOT NULL,
            updated_at   REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS photos (
            photo_id         TEXT PRIMARY KEY,
            project_id       TEXT NOT NULL
                             REFERENCES projects(project_id),
            original_sha256   TEXT NOT NULL,
            original_filename TEXT NOT NULL,
            mime_type        TEXT NOT NULL,
            byte_size        INTEGER NOT NULL,
            captured_at      REAL,
            tags             TEXT NOT NULL DEFAULT '[]',
            category         TEXT NOT NULL DEFAULT '',
            note             TEXT NOT NULL DEFAULT '',
            has_original_on_disk INTEGER NOT NULL DEFAULT 0,
            is_bound         INTEGER NOT NULL DEFAULT 0,
            created_at       REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_photos_project
            ON photos(project_id, created_at);
        CREATE TABLE IF NOT EXISTS evidence_meta (
            photo_id       TEXT PRIMARY KEY
                           REFERENCES photos(photo_id),
            payload_sha256 TEXT NOT NULL,
            signature_der BLOB,
            signature_alg TEXT NOT NULL DEFAULT 'ecdsa-p256-sha256',
            format        TEXT NOT NULL DEFAULT 'WorkCam-Sig-v1.1',
            signed_at     REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS outbox (
            operation_id     TEXT PRIMARY KEY,
            op               TEXT NOT NULL,
            payload_json     TEXT NOT NULL,
            depends_on       TEXT NOT NULL DEFAULT '[]',
            state            TEXT NOT NULL DEFAULT 'pending'
                             CHECK (state IN ('pending','sending',
                                             'acknowledged','failed',
                                             'conflict')),
            attempts        INTEGER NOT NULL DEFAULT 0,
            next_attempt_at REAL,
            last_error      TEXT
        );
        CREATE TABLE IF NOT EXISTS sync_cursors (
            owner_id    TEXT NOT NULL,
            entity_type TEXT NOT NULL,
            position    INTEGER NOT NULL,
            PRIMARY KEY (owner_id, entity_type)
        );
        CREATE TABLE IF NOT EXISTS id_map (
            entity_type TEXT NOT NULL,
            local_id    TEXT NOT NULL,
            server_id   TEXT NOT NULL,
            PRIMARY KEY (entity_type, local_id)
        );
        CREATE TABLE IF NOT EXISTS issues (
            issue_id    TEXT PRIMARY KEY,
            project_id TEXT NOT NULL REFERENCES projects(project_id),
            title      TEXT NOT NULL,
            severity   TEXT NOT NULL
                       CHECK (severity IN
                              ('low','medium','high','critical')),
            assignee   TEXT NOT NULL DEFAULT '',
            due_date   REAL,
            note       TEXT NOT NULL DEFAULT '',
            state      TEXT NOT NULL DEFAULT 'open'
                       CHECK (state IN ('open','in_progress',
                                       'resolved','closed')),
            created_at REAL NOT NULL
        );
        """,
        // v2 (MARATHON-02 B14): photo archive - the lock, not a
        // delete. Mirrors Core/Storage/LocalDatabase.swift's
        // MIGRATIONS[1] + the Python mirror suite.
        """
        ALTER TABLE photos ADD COLUMN state TEXT
            NOT NULL DEFAULT 'active'
            CHECK (state IN ('active','archived'));
        """,
        // v3 (MARATHON-02 B05/D13): the engineering location
        // hierarchy frozen at the shutter rides the photo row.
        """
        ALTER TABLE photos ADD COLUMN location_display TEXT
            NOT NULL DEFAULT '';
        """,
        // v4 (MARATHON-02 G10/G11): the issues' revision column -
        // the CAS base for issue_update ops (the server twin:
        // _require_revision on expected_revision).
        """
        ALTER TABLE issues ADD COLUMN revision INTEGER
            NOT NULL DEFAULT 1;
        """,
        // v5 (MARATHON-02 I05/I06): the human-confirmed text
        // store (the OCRContract twin: searchable ONLY after the
        // explicit confirmation).
        """
        CREATE TABLE IF NOT EXISTS confirmed_text (
            photo_id     TEXT NOT NULL
                         REFERENCES photos(photo_id),
            field_kind   TEXT NOT NULL
                         CHECK (field_kind IN
                         ('serial_number','model_plate',
                          'measurement_reading','location_label',
                          'date_code','barcode_text','other')),
            text         TEXT NOT NULL,
            normalized   TEXT NOT NULL,
            confirmed_by TEXT NOT NULL,
            confirmed_at REAL NOT NULL,
            PRIMARY KEY (photo_id, field_kind)
        );
        """,
        // v6 (MARATHON-02 G12/G13): the remediation photo links
        // (the local twin of the server's mvp_issue_photos).
        """
        CREATE TABLE IF NOT EXISTS issue_photo_links (
            issue_id   TEXT NOT NULL
                       REFERENCES issues(issue_id),
            photo_id   TEXT NOT NULL
                       REFERENCES photos(photo_id),
            role       TEXT NOT NULL
                       CHECK (role IN ('before','progress','after')),
            linked_at  REAL NOT NULL,
            PRIMARY KEY (issue_id, photo_id, role)
        );
        """,
        // v7 (BREAKTHROUGH-01 A02/A03): the cross-resource
        // transaction journal (the intent log).
        """
        CREATE TABLE IF NOT EXISTS capture_journal (
            photo_id   TEXT PRIMARY KEY,
            digest     TEXT NOT NULL,
            state      TEXT NOT NULL DEFAULT 'pending'
                       CHECK (state IN ('pending','interrupted')),
            started_at REAL NOT NULL
        );
        """,
        // v8 (FINAL-MARATHON-03 C11): the annotations table
        // (the editor's REAL persistence - the points carry
        // the normalized (u,v) JSON pairs; the kind is the
        // closed 9-word vocabulary; the version column is the
        // editor history chain's optimistic base).
        """
        CREATE TABLE IF NOT EXISTS annotations (
            annotation_id TEXT PRIMARY KEY,
            photo_id     TEXT NOT NULL
                         REFERENCES photos(photo_id),
            kind         TEXT NOT NULL
                         CHECK (kind IN ('point','arrow',
                               'rectangle','ellipse','freehand',
                               'text','polygon',
                               'measurement_line',
                               'number_marker')),
            points_json  TEXT NOT NULL,
            color_hex    TEXT NOT NULL DEFAULT '#FF6600',
            stroke_width REAL NOT NULL DEFAULT 3.0,
            text_content TEXT,
            marker_number INTEGER,
            z_order      INTEGER NOT NULL DEFAULT 0,
            version      INTEGER NOT NULL DEFAULT 1,
            updated_at   REAL NOT NULL
        );
        """,
        // v9 (FINAL-MARATHON-03 C05): the text/number annotations'
        // font scale - a PRESENTATION attribute (the editor layer
        // owns it; WorkCamGeometry.Annotation stays pure geometry).
        // 1.0 = the legacy default; the four editor choices are
        // 0.75 / 1.0 / 1.5 / 2.0. (Deliberately NOT in the v8 DDL:
        // the v8 ladder is frozen history - fresh and migrated
        // databases BOTH take this ALTER.)
        """
        ALTER TABLE annotations ADD COLUMN font_size REAL
            NOT NULL DEFAULT 1.0;
        """,
        // v10 (FINAL-MARATHON-03 G08/J10): the measurement records
        // - the measurement surface's REAL persistence and the
        // composer's data source (the value_text is the display
        // string with its unit; value_meters is the numeric form
        // for future aggregation; photo_id is OPTIONAL - a
        // point-cloud measurement may not reference a captured
        // photo).
        """
        CREATE TABLE IF NOT EXISTS measurements (
            measurement_id TEXT PRIMARY KEY,
            project_id    TEXT NOT NULL
                          REFERENCES projects(project_id),
            photo_id      TEXT
                          REFERENCES photos(photo_id),
            label         TEXT NOT NULL,
            value_text    TEXT NOT NULL,
            value_meters  REAL,
            measured_at   REAL NOT NULL,
            created_at    REAL NOT NULL
        );
        """,
        // v11 (ULTIMATE-OFFENSIVE-01 L13, the D12 residue): the
        // branding settings KV - the company name, the report-
        // number prefix, and the logo's digest reference (the
        // logo BYTES live in the digest-addressed store; only the
        // reference rides here). One row per key, global scope.
        """
        CREATE TABLE IF NOT EXISTS brand_settings (
            key        TEXT PRIMARY KEY,
            value      TEXT NOT NULL,
            updated_at REAL NOT NULL
        );
        """,
    ]
}

// MARK: - the SQL statements (the app adapter binds them; the
// tests + mirror suite pin them)

public enum LocalSQL {
    public static let beginImmediate = "BEGIN IMMEDIATE;"
    public static let commit = "COMMIT;"
    public static let rollback = "ROLLBACK;"

    public static let upsertProject = """
    INSERT OR REPLACE INTO projects
    (project_id, name, description, site_address, status,
     revision, created_at, updated_at)
    VALUES (?,?,?,?,?,?,?,?);
    """

    public static let listProjects = """
    SELECT project_id, name, description, site_address, status,
           revision, created_at, updated_at
    FROM projects ORDER BY created_at;
    """

    public static let upsertPhoto = """
    INSERT OR REPLACE INTO photos
    (photo_id, project_id, original_sha256, original_filename,
     mime_type, byte_size, captured_at, tags, category, note,
     has_original_on_disk, is_bound, created_at, state,
     location_display)
    VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?);
    """

    public static let photosByProject = """
    SELECT photo_id, project_id, original_sha256,
           original_filename, mime_type, byte_size, captured_at,
           tags, category, note, has_original_on_disk, is_bound,
           created_at, state, location_display
    FROM photos WHERE project_id = ? ORDER BY created_at;
    """

    /// B14: the state-filtered read (includeDeleted's real
    /// implementation - the archived rows stay in the file and
    /// are only excluded from the ACTIVE grid).
    public static let photosByProjectInState = """
    SELECT photo_id, project_id, original_sha256,
           original_filename, mime_type, byte_size, captured_at,
           tags, category, note, has_original_on_disk, is_bound,
           created_at, state, location_display
    FROM photos WHERE project_id = ? AND state = ?
          ORDER BY created_at;
    """

    /// B07: the keyset page - created_at strictly BEFORE the
    /// cursor row, bounded by LIMIT. No OFFSET anywhere (the
    /// drift-free pagination contract the rule suite pins).
    public static let photosByProjectBefore = """
    SELECT photo_id, project_id, original_sha256,
           original_filename, mime_type, byte_size, captured_at,
           tags, category, note, has_original_on_disk, is_bound,
           created_at, state, location_display
    FROM photos WHERE project_id = ? AND created_at < ?
          ORDER BY created_at DESC LIMIT ?;
    """

    public static let upsertEvidence = """
    INSERT OR REPLACE INTO evidence_meta
    (photo_id, payload_sha256, signature_der, signature_alg,
     format, signed_at)
    VALUES (?,?,?,?,?,?);
    """

    public static let evidenceForPhoto = """
    SELECT payload_sha256, signature_alg, format, signed_at
    FROM evidence_meta WHERE photo_id = ?;
    """

    public static let upsertOutbox = """
    INSERT OR REPLACE INTO outbox
    (operation_id, op, payload_json, depends_on, state,
     attempts, next_attempt_at, last_error)
    VALUES (?,?,?,?,?,?,?,?);
    """

    public static let pendingOutbox = """
    SELECT operation_id, op, payload_json, depends_on, state,
           attempts, next_attempt_at, last_error
    FROM outbox WHERE state != 'acknowledged'
    ORDER BY operation_id;
    """

    public static let markOutboxState = """
    UPDATE outbox SET state = ?, attempts = ?,
                      next_attempt_at = ?, last_error = ?
    WHERE operation_id = ?;
    """

    public static let upsertCursor = """
    INSERT OR REPLACE INTO sync_cursors
    (owner_id, entity_type, position)
    VALUES (?,?,?);
    """

    public static let cursor = """
    SELECT position FROM sync_cursors
    WHERE owner_id = ? AND entity_type = ?;
    """

    public static let mapIDs = """
    INSERT OR REPLACE INTO id_map
    (entity_type, local_id, server_id)
    VALUES (?,?,?);
    """

    public static let serverIDForLocal = """
    SELECT server_id FROM id_map
    WHERE entity_type = ? AND local_id = ?;
    """

    public static let upsertIssue = """
    INSERT OR REPLACE INTO issues
    (issue_id, project_id, title, severity, assignee, due_date,
     note, state, created_at, revision)
    VALUES (?,?,?,?,?,?,?,?,?,?);
    """

    public static let issuesByProject = """
    SELECT issue_id, project_id, title, severity, assignee,
           due_date, note, state, created_at, revision
    FROM issues WHERE project_id = ? ORDER BY created_at;
    """

    /// The exact-row read by PRIMARY KEY (the state machine's
    /// load path - one issue, one honest row).
    public static let issueByID = """
    SELECT issue_id, project_id, title, severity, assignee,
           due_date, note, state, created_at, revision
    FROM issues WHERE issue_id = ?;
    """

    // MARK: I05/I06 - the confirmed-text store

    public static let upsertConfirmedText = """
    INSERT OR REPLACE INTO confirmed_text
    (photo_id, field_kind, text, normalized, confirmed_by,
     confirmed_at)
    VALUES (?,?,?,?,?,?);
    """

    /// The offline search: normalized LIKE (the search key is
    /// pre-normalized at write time - casefold + whitespace
    /// collapse; the query normalizes the SAME way, so the match
    /// is deterministic across both ladders).
    public static let searchConfirmedText = """
    SELECT photo_id, field_kind, text, confirmed_by, confirmed_at
    FROM confirmed_text WHERE normalized LIKE ?
    ORDER BY photo_id, field_kind;
    """

    public static let confirmedTextByPhoto = """
    SELECT photo_id, field_kind, text, confirmed_by, confirmed_at
    FROM confirmed_text WHERE photo_id = ?
    ORDER BY field_kind;
    """

    // MARK: G12/G13 - the remediation photo links

    public static let linkIssuePhoto = """
    INSERT OR IGNORE INTO issue_photo_links
    (issue_id, photo_id, role, linked_at)
    VALUES (?,?,?,?);
    """

    public static let unlinkIssuePhoto = """
    DELETE FROM issue_photo_links
    WHERE issue_id = ? AND photo_id = ? AND role = ?;
    """

    public static let photoLinksByIssue = """
    SELECT issue_id, photo_id, role, linked_at
    FROM issue_photo_links WHERE issue_id = ?
    ORDER BY role, linked_at;
    """

    // MARK: C11 (FINAL-MARATHON-03) - the annotations

    public static let upsertAnnotation = """
    INSERT OR REPLACE INTO annotations
    (annotation_id, photo_id, kind, points_json, color_hex,
     stroke_width, text_content, marker_number, z_order,
     version, updated_at, font_size)
    VALUES (?,?,?,?,?,?,?,?,?,?,?,?);
    """

    public static let annotationsByPhoto = """
    SELECT annotation_id, photo_id, kind, points_json,
           color_hex, stroke_width, text_content,
           marker_number, z_order, version, updated_at,
           font_size
    FROM annotations WHERE photo_id = ? ORDER BY z_order;
    """

    public static let deleteAnnotation = """
    DELETE FROM annotations WHERE annotation_id = ?;
    """

    public static let deleteAnnotationsByPhoto = """
    DELETE FROM annotations WHERE photo_id = ?;
    """

    // MARK: G08/J10 (FINAL-MARATHON-03) - the measurements

    public static let upsertMeasurement = """
    INSERT OR REPLACE INTO measurements
    (measurement_id, project_id, photo_id, label, value_text,
     value_meters, measured_at, created_at)
    VALUES (?,?,?,?,?,?,?,?);
    """

    public static let measurementsByProject = """
    SELECT measurement_id, project_id, photo_id, label,
           value_text, value_meters, measured_at, created_at
    FROM measurements WHERE project_id = ?
    ORDER BY created_at;
    """

    // MARK: L13 (ULTIMATE-OFFENSIVE-01) - the branding KV

    public static let upsertBrandSetting = """
    INSERT OR REPLACE INTO brand_settings
    (key, value, updated_at)
    VALUES (?,?,?);
    """

    public static let brandValue = """
    SELECT value FROM brand_settings WHERE key = ?;
    """

    public static let allBrandSettings = """
    SELECT key, value, updated_at FROM brand_settings
    ORDER BY key;
    """
}

// MARK: - the row-model mappers (pure Foundation; the adapter
// produces columns, these build the sync models IN THIS MODULE)

public enum LocalRowMappers {

    public static func project(
        id: String, name: String, description: String,
        site: String, status: String, revision: Int64,
        created: Double, updated: Double) -> ProjectRecord {
        ProjectRecord(
            projectID: id, name: name, description: description,
            siteAddress: site, status: status,
            revision: Int(revision),
            createdAt: Date(timeIntervalSince1970: created),
            updatedAt: Date(timeIntervalSince1970: updated))
    }

    public static func photo(
        id: String, projectID: String, sha: String,
        filename: String, mime: String, size: Int64,
        captured: Double?, onDisk: Int64, bound: Int64,
        created: Double,
        tagsJSON: String = "[]", category: String = "",
        note: String = "", state: String = "active",
        locationDisplay: String = "")
            -> PhotoRecord {
        PhotoRecord(
            photoID: id, projectID: projectID,
            originalSHA256: sha.isEmpty ? nil : sha,
            originalFilename: filename, mimeType: mime,
            byteSize: Int(size),
            capturedAt: captured.map {
                Date(timeIntervalSince1970: $0) },
            tags: Self.decodeTags(tagsJSON),
            category: category,
            note: note,
            hasOriginalOnDisk: onDisk != 0,
            isBound: bound != 0,
            state: state,
            locationPathDisplay: locationDisplay,
            createdAt: Date(timeIntervalSince1970: created))
    }

    /// The tags column stores a JSON array ("[\"a\",\"b\"]").
    /// A malformed value decodes to empty - the row is never
    /// lost over one bad cell (the honest degradation).
    public static func decodeTags(_ json: String) -> Set<String> {
        guard let data = json.data(using: .utf8),
              let list = try? JSONDecoder().decode(
                  [String].self, from: data) else { return [] }
        return Set(list)
    }

    public static func encodeTags(_ tags: Set<String>) -> String {
        let sorted = Array(tags).sorted()
        guard let data = try? JSONEncoder().encode(sorted),
              let json = String(data: data, encoding: .utf8)
        else { return "[]" }
        return json
    }
}
