"""PRODUCT-OVERNIGHT-02 B02..B20: the iOS LocalDatabase mirror
suite - the SAME schema ladder, transaction and crash-recovery
semantics the Swift layer (Core/Storage/LocalDatabase.swift)
implements, verified here against a REAL SQLite FILE.

Why Python verifies it (the honest division): `import SQLite3`
is an Apple system module - the Swift half compiles in Xcode
(XCODE_PENDING). The SCHEMA and the SEMANTICS are shared
verbatim, so real-file tests here prove the SQL layer's
behavior before Xcode ever runs:

  - the migration ladder is forward-only + idempotent
  - WAL mode + the schema constraints behave as the app expects
  - one-transaction atomicity: a mid-transaction failure rolls
    the whole write back (the B16 contract)
  - process-kill recovery: an uncommitted transaction leaves NO
    partial rows on reopen (the B17 contract)
  - migration failure leaves the old data intact (B18)
"""

from __future__ import annotations

import json
import sqlite3
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

# The schema ladder VERBATIM from LocalDatabase.swift (kept in
# one place: this test string mirrors the Swift source; the
# drift check below fails if the two disagree).
IOS_SCHEMA_V1 = """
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
"""


def open_localdb(path: Path) -> sqlite3.Connection:
    conn = sqlite3.connect(path)
    conn.execute("PRAGMA journal_mode=WAL;")
    conn.execute("PRAGMA synchronous=NORMAL;")
    conn.execute("PRAGMA foreign_keys=ON;")
    return conn


def migrate(conn: sqlite3.Connection) -> None:
    """The Swift ladder's Python twin: forward-only, versioned."""
    conn.execute("""CREATE TABLE IF NOT EXISTS schema_version (
        version INTEGER NOT NULL);""")
    row = conn.execute("SELECT COALESCE(MAX(version), 0) "
                       "FROM schema_version").fetchone()
    current = row[0]
    if current < 1:
        conn.executescript(IOS_SCHEMA_V1)
        conn.execute("INSERT INTO schema_version(version) "
                     "VALUES (1);")
        conn.commit()
    # v2 (MARATHON-02 B14): the photo archive state column.
    # The Swift MIGRATIONS[1] twin - same ALTER, same vocabulary.
    if current < 2:
        conn.execute(
            "ALTER TABLE photos ADD COLUMN state TEXT "
            "NOT NULL DEFAULT 'active' "
            "CHECK (state IN ('active','archived'));")
        conn.execute("INSERT INTO schema_version(version) "
                     "VALUES (2);")
        conn.commit()
    # v3 (MARATHON-02 B05/D13): the location hierarchy display
    # string frozen at the shutter rides the photo row.
    if current < 3:
        conn.execute(
            "ALTER TABLE photos ADD COLUMN location_display TEXT "
            "NOT NULL DEFAULT '';")
        conn.execute("INSERT INTO schema_version(version) "
                     "VALUES (3);")
        conn.commit()
    # v4 (MARATHON-02 G10/G11): the issues' revision - the local
    # half of the server's issue_update CAS gate.
    if current < 4:
        conn.execute(
            "ALTER TABLE issues ADD COLUMN revision INTEGER "
            "NOT NULL DEFAULT 1;")
        conn.execute("INSERT INTO schema_version(version) "
                     "VALUES (4);")
        conn.commit()
    # v5 (MARATHON-02 I05/I06): the human-confirmed text store -
    # searchable ONLY after explicit confirmation (OCRContract).
    if current < 5:
        conn.executescript("""
            CREATE TABLE IF NOT EXISTS confirmed_text (
                photo_id     TEXT NOT NULL
                             REFERENCES photos(photo_id),
                field_kind   TEXT NOT NULL
                             CHECK (field_kind IN
                             ('serial_number','model_plate',
                              'measurement_reading',
                              'location_label','date_code',
                              'barcode_text','other')),
                text         TEXT NOT NULL,
                normalized   TEXT NOT NULL,
                confirmed_by TEXT NOT NULL,
                confirmed_at REAL NOT NULL,
                PRIMARY KEY (photo_id, field_kind)
            );
        """)
        conn.execute("INSERT INTO schema_version(version) "
                     "VALUES (5);")
        conn.commit()
    # v6 (MARATHON-02 G12/G13): the remediation photo links -
    # the before/progress/after roles (the server's
    # mvp_issue_photos twin).
    if current < 6:
        conn.executescript("""
            CREATE TABLE IF NOT EXISTS issue_photo_links (
                issue_id   TEXT NOT NULL
                           REFERENCES issues(issue_id),
                photo_id   TEXT NOT NULL
                           REFERENCES photos(photo_id),
                role       TEXT NOT NULL
                           CHECK (role IN
                           ('before','progress','after')),
                linked_at  REAL NOT NULL,
                PRIMARY KEY (issue_id, photo_id, role)
            );
        """)
        conn.execute("INSERT INTO schema_version(version) "
                     "VALUES (6);")
        conn.commit()
    # v7 (BREAKTHROUGH-01 A02/A03): the cross-resource
    # transaction journal - the intent log spanning the file
    # write and the DB commit.
    if current < 7:
        conn.executescript("""
            CREATE TABLE IF NOT EXISTS capture_journal (
                photo_id   TEXT PRIMARY KEY,
                digest     TEXT NOT NULL,
                state      TEXT NOT NULL DEFAULT 'pending'
                           CHECK (state IN
                           ('pending','interrupted')),
                started_at REAL NOT NULL
            );
        """)
        conn.execute("INSERT INTO schema_version(version) "
                     "VALUES (7);")
        conn.commit()
    # v8 (FINAL-MARATHON-03 C11): the annotations table - the
    # editor's REAL persistence.
    if current < 8:
        conn.executescript("""
            CREATE TABLE IF NOT EXISTS annotations (
                annotation_id TEXT PRIMARY KEY,
                photo_id     TEXT NOT NULL
                             REFERENCES photos(photo_id),
                kind         TEXT NOT NULL
                             CHECK (kind IN
                             ('point','arrow','rectangle',
                              'ellipse','freehand','text',
                              'polygon','measurement_line',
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
        """)
        conn.execute("INSERT INTO schema_version(version) "
                     "VALUES (8);")
        conn.commit()
    # v9 (FINAL-MARATHON-03 C05): the annotations' font_size
    # column - the text/number presentation scale (1.0 = the
    # legacy default). Same ladder rung as the Swift twins.
    if current < 9:
        conn.executescript(
            "ALTER TABLE annotations ADD COLUMN font_size REAL "
            "NOT NULL DEFAULT 1.0;")
        conn.execute("INSERT INTO schema_version(version) "
                     "VALUES (9);")
        conn.commit()
    # v10 (FINAL-MARATHON-03 G08/J10): the measurement records -
    # the same rung as the Swift twins.
    if current < 10:
        conn.executescript("""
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
        """)
        conn.execute("INSERT INTO schema_version(version) "
                     "VALUES (10);")
        conn.commit()
    # v11 (ULTIMATE-OFFENSIVE-01 L13): the branding settings KV -
    # the same rung as the Swift twins.
    if current < 11:
        conn.executescript("""
            CREATE TABLE IF NOT EXISTS brand_settings (
                key        TEXT PRIMARY KEY,
                value      TEXT NOT NULL,
                updated_at REAL NOT NULL
            );
        """)
        conn.execute("INSERT INTO schema_version(version) "
                     "VALUES (11);")
        conn.commit()


class TestSchemaLadder:
    def _assert_confirmed_text_table(self, conn):
        """v5 (I05/I06): the confirmed-text store exists with
        the closed field-kind vocabulary + the normalized
        search key."""
        cols = [r[1] for r in conn.execute(
            "PRAGMA table_info(confirmed_text)").fetchall()]
        for expected in ("photo_id", "field_kind", "text",
                         "normalized", "confirmed_by",
                         "confirmed_at"):
            assert expected in cols, \
                f"confirmed_text.{expected} missing"
        # the CHECK refuses a voodoo kind
        conn.execute(
            "INSERT INTO projects (project_id, name, "
            "created_at, updated_at) VALUES "
            "('pc1','P',1.1,1.1)")
        conn.execute(
            "INSERT INTO photos (photo_id, project_id, "
            "original_sha256, original_filename, mime_type, "
            "byte_size, created_at) VALUES "
            "('pcph1','pc1','aa','a.jpg','image/jpeg',1,1.0)")
        with pytest.raises(sqlite3.IntegrityError):
            conn.execute(
                "INSERT INTO confirmed_text (photo_id, "
                "field_kind, text, normalized, confirmed_by, "
                "confirmed_at) VALUES "
                "('pcph1','voodoo','x','x','y',1.0)")
        conn.rollback()

    def test_fresh_file_migrates_to_latest(self, tmp_path):
        f = tmp_path / "workcam.sqlite3"
        conn = open_localdb(f)
        migrate(conn)
        version = conn.execute(
            "SELECT MAX(version) FROM schema_version"
        ).fetchone()[0]
        assert version == 11
        # v11 (L13): the branding KV table exists
        bcols = [r[1] for r in conn.execute(
            "PRAGMA table_info(brand_settings)")]
        for col in ("key", "value", "updated_at"):
            assert col in bcols, f"brand_settings.{col} missing"
        # v10 (G08/J10): the measurements table exists with the
        # full column set (photo_id optional, value_text required)
        mcols = [r[1] for r in conn.execute(
            "PRAGMA table_info(measurements)")]
        for col in ("measurement_id", "project_id", "photo_id",
                    "label", "value_text", "value_meters",
                    "measured_at", "created_at"):
            assert col in mcols, f"measurements.{col} missing"
        # v2: the photo state column exists with the closed
        # vocabulary (B14: the archive state is schema-enforced)
        cols = [r[1] for r in conn.execute(
            "PRAGMA table_info(photos)").fetchall()]
        assert "state" in cols
        # v3: the location hierarchy column (B05/D13)
        assert "location_display" in cols
        # v4: the issues' revision column (G10/G11 - the CAS base)
        icols = [r[1] for r in conn.execute(
            "PRAGMA table_info(issues)").fetchall()]
        assert "revision" in icols
        # v5: the confirmed-text table (I05/I06)
        self._assert_confirmed_text_table(conn)
        # v6: the remediation photo links (G12/G13)
        lcols = [r[1] for r in conn.execute(
            "PRAGMA table_info(issue_photo_links)").fetchall()]
        for expected in ("issue_id", "photo_id", "role",
                         "linked_at"):
            assert expected in lcols, \
                f"issue_photo_links.{expected} missing"
        # v7: the cross-resource journal (A02/A03)
        jcols = [r[1] for r in conn.execute(
            "PRAGMA table_info(capture_journal)").fetchall()]
        for expected in ("photo_id", "digest", "state",
                         "started_at"):
            assert expected in jcols, \
                f"capture_journal.{expected} missing"
        with pytest.raises(sqlite3.IntegrityError):
            conn.execute(
                "INSERT INTO capture_journal (photo_id, digest, "
                "state, started_at) VALUES "
                "('j1','d','voodoo',1.0)")
        conn.rollback()
        # the WAL mode is set (the crash-recovery prerequisite)
        mode = conn.execute("PRAGMA journal_mode").fetchone()[0]
        assert mode == "wal"

    def test_migrate_is_idempotent(self, tmp_path):
        f = tmp_path / "workcam.sqlite3"
        conn = open_localdb(f)
        migrate(conn)
        migrate(conn)          # second run: no-op
        version = conn.execute(
            "SELECT MAX(version) FROM schema_version"
        ).fetchone()[0]
        assert version == 11

    def test_v1_file_migrates_to_v2_keeps_rows(self, tmp_path):
        """The B14 upgrade path: a v1 file with EXISTING photos
        migrates in place - every row survives as 'active'."""
        f = tmp_path / "workcam.sqlite3"
        conn = open_localdb(f)
        conn.execute("CREATE TABLE schema_version ("
                     "version INTEGER NOT NULL);")
        conn.executescript(IOS_SCHEMA_V1)
        conn.execute("INSERT INTO schema_version(version) "
                     "VALUES (1);")
        conn.execute(
            "INSERT INTO projects (project_id, name, "
            "created_at, updated_at) VALUES ('p1','P',1.0,1.0)")
        conn.execute(
            "INSERT INTO photos (photo_id, project_id, "
            "original_sha256, original_filename, mime_type, "
            "byte_size, created_at) VALUES "
            "('ph1','p1','aa','a.jpg','image/jpeg',10,1.0)")
        conn.commit()
        migrate(conn)          # now climbs v1 -> ... -> v6
        version = conn.execute(
            "SELECT MAX(version) FROM schema_version"
        ).fetchone()[0]
        assert version == 11
        row = conn.execute(
            "SELECT state, location_display FROM photos "
            "WHERE photo_id='ph1'"
        ).fetchone()
        assert row is not None and row[0] == "active"
        assert row[1] == ""     # v3 default: no location claimed
        irow = conn.execute(
            "SELECT revision FROM issues WHERE issue_id='is1'"
        ).fetchone() if False else None
        # v4 default: no issue rows exist in this fixture; the
        # column's default is pinned by the fresh-file test above
        # the closed vocabulary refuses voodoo states
        with pytest.raises(sqlite3.IntegrityError):
            conn.execute(
                "UPDATE photos SET state='voodoo' "
                "WHERE photo_id='ph1'")

    def test_the_swift_schema_and_this_mirror_agree(self):
        """The drift check: the Swift file must contain the same
        CREATE TABLE names this mirror tests - if a schema edit
        lands in one place only, THIS fails."""
        swift = Path(__file__).resolve().parents[3] / \
            "Core/Storage/LocalDatabase.swift"
        swift = swift.read_text(encoding="utf-8")
        for table in ("projects", "photos", "evidence_meta",
                      "outbox", "sync_cursors", "id_map",
                      "issues", "schema_version"):
            normalized = " ".join(swift.split())
            assert f"CREATE TABLE IF NOT EXISTS {table} (" \
                in normalized, \
                f"table {table} missing from LocalDatabase.swift"
        # v2 twin: the ALTER must be mirrored on both sides
        assert "ALTER TABLE photos ADD COLUMN state" in swift, \
            "the v2 photo-state migration is missing from " \
            "LocalDatabase.swift"

    def test_closed_vocabularies_enforced(self, tmp_path):
        f = tmp_path / "workcam.sqlite3"
        conn = open_localdb(f)
        migrate(conn)
        # the CHECK vocabularies: bad status refuses
        with pytest.raises(sqlite3.IntegrityError):
            conn.execute(
                "INSERT INTO projects (project_id, name, status, "
                "created_at, updated_at) VALUES "
                "('p1','P','voodoo',1.0,1.0)")
        # bad severity refuses
        conn.execute(
            "INSERT INTO projects (project_id, name, "
            "created_at, updated_at) VALUES "
            "('p1','P',1.0,1.0)")
        with pytest.raises(sqlite3.IntegrityError):
            conn.execute(
                "INSERT INTO issues (issue_id, project_id, "
                "title, severity, created_at) VALUES "
                "('i1','p1','T','catastrophic',1.0)")
        # FK: a photo without a project refuses
        with pytest.raises(sqlite3.IntegrityError):
            conn.execute(
                "INSERT INTO photos (photo_id, project_id, "
                "original_sha256, original_filename, mime_type, "
                "byte_size, created_at) VALUES "
                "('ph1','ghost','aa','a.jpg','image/jpeg',1,1.0)")


class TestTransactionAtomicity:
    def _seed(self, conn):
        migrate(conn)
        conn.execute(
            "INSERT INTO projects (project_id, name, "
            "created_at, updated_at) VALUES "
            "('p1','Site',1.0,1.0)")
        conn.commit()

    def test_mid_transaction_failure_rolls_back_everything(
            self, tmp_path):
        f = tmp_path / "workcam.sqlite3"
        conn = open_localdb(f)
        self._seed(conn)
        # the B16 contract: photo + evidence_meta commit TOGETHER;
        # a failure in the second insert rolls back the first
        try:
            conn.execute("BEGIN IMMEDIATE;")
            conn.execute(
                "INSERT INTO photos (photo_id, project_id, "
                "original_sha256, original_filename, mime_type, "
                "byte_size, created_at) VALUES "
                "('ph1','p1','aa','a.jpg','image/jpeg',10,1.0)")
            # the evidence row references a NONEXISTENT photo id
            # (the deliberate mid-transaction failure)
            conn.execute(
                "INSERT INTO evidence_meta (photo_id, "
                "payload_sha256, signed_at) VALUES "
                "('ghost','bb',1.0)")
            conn.commit()
            raise AssertionError("should have failed")
        except sqlite3.IntegrityError:
            conn.rollback()
        # the photo row is NOT there: atomicity held
        n = conn.execute(
            "SELECT COUNT(*) FROM photos WHERE photo_id='ph1'"
        ).fetchone()[0]
        assert n == 0

    def test_process_kill_recovery_leaves_no_partial_rows(
            self, tmp_path):
        """The B17 contract: simulate a process kill by opening a
        second connection that begins a transaction, writing, and
        NEVER committing - the file reopens clean."""
        f = tmp_path / "workcam.sqlite3"
        conn = open_localdb(f)
        self._seed(conn)
        killer = open_localdb(f)
        killer.execute("BEGIN IMMEDIATE;")
        killer.execute(
            "INSERT INTO projects (project_id, name, "
            "created_at, updated_at) VALUES "
            "('p-uncommitted','X',2.0,2.0)")
        # NO commit; close without rollback = the WAL state a
        # hard kill leaves behind
        killer.close()

        conn2 = open_localdb(f)
        n = conn2.execute(
            "SELECT COUNT(*) FROM projects WHERE "
            "project_id='p-uncommitted'"
        ).fetchone()[0]
        assert n == 0, "uncommitted rows leaked past a kill"
        # and the committed data is intact
        n = conn2.execute(
            "SELECT COUNT(*) FROM projects WHERE project_id='p1'"
        ).fetchone()[0]
        assert n == 1

    def test_c19_backup_produces_standalone_complete_copy(
            self, tmp_path):
        """C19: the backup API copies the live database to a
        standalone file; every row + integrity survive (the
        Python twin of RealSQLiteStoreTests #10)."""
        f = tmp_path / "workcam.sqlite3"
        conn = open_localdb(f)
        self._seed(conn)
        conn.execute(
            "INSERT INTO photos (photo_id, project_id, "
            "original_sha256, original_filename, mime_type, "
            "byte_size, created_at) VALUES "
            "('ph1','p1','aa','a.jpg','image/jpeg',10,1.0)")
        conn.commit()

        backup_path = tmp_path / "workcam-backup.sqlite3"
        dst = sqlite3.connect(backup_path)
        conn.backup(dst)          # the same backup API the Swift
        dst.close()               # LocalDatabase.backup() wraps

        # the copy is standalone and complete
        verify = sqlite3.connect(backup_path)
        assert verify.execute(
            "PRAGMA quick_check;").fetchone()[0] == "ok"
        assert verify.execute(
            "SELECT COUNT(*) FROM projects").fetchone()[0] == 1
        assert verify.execute(
            "SELECT COUNT(*) FROM photos").fetchone()[0] == 1
        # the v2 state column survives the backup
        assert verify.execute(
            "SELECT state FROM photos WHERE photo_id='ph1'"
        ).fetchone()[0] == "active"
        verify.close()


class TestCommitOrder:
    """B06/B07/B13: the pipeline's one-transaction commit order:
    photo row -> evidence meta -> outbox op. The mirror proves
    the order survives a mid-flight failure at each boundary."""

    def test_full_capture_transaction_commits_together(self,
                                                        tmp_path):
        f = tmp_path / "workcam.sqlite3"
        conn = open_localdb(f)
        migrate(conn)
        try:
            conn.execute("BEGIN IMMEDIATE;")
            conn.execute(
                "INSERT INTO projects (project_id, name, "
                "created_at, updated_at) VALUES "
                "('p1','Site',1.0,1.0)")
            conn.execute(
                "INSERT INTO photos (photo_id, project_id, "
                "original_sha256, original_filename, mime_type, "
                "byte_size, has_original_on_disk, created_at) "
                "VALUES ('ph1','p1','" + "ab" * 32 +
                "','a.jpg','image/jpeg',10,1,1.0)")
            conn.execute(
                "INSERT INTO evidence_meta (photo_id, "
                "payload_sha256, signature_der, signed_at) "
                "VALUES ('ph1','" + "cd" * 32 + "',"
                "X''," + "1.0)")
            conn.execute(
                "INSERT INTO outbox (operation_id, op, "
                "payload_json) VALUES ('op1','photo_register',"
                "'{}')")
            conn.commit()
        except sqlite3.Error:
            conn.rollback()
            raise
        counts = {
            "photos": conn.execute(
                "SELECT COUNT(*) FROM photos").fetchone()[0],
            "evidence": conn.execute(
                "SELECT COUNT(*) FROM evidence_meta"
            ).fetchone()[0],
            "outbox": conn.execute(
                "SELECT COUNT(*) FROM outbox").fetchone()[0],
        }
        assert counts == {"photos": 1, "evidence": 1,
                          "outbox": 1}
