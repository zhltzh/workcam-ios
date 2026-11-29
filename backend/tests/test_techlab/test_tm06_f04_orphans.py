"""TM-06 F04 tests: orphan identification + the safe-recovery
contract over a REAL store + REAL DB (per-test isolated).

The red lines tested:
  - the scan is READ-ONLY: rows/files untouched by the scan itself
  - unregistered bytes propose REGISTER, never delete
  - missing/corrupt originals are flagged data-loss, never
    fabricated back
  - dangling links/annotations are reported by name
"""

from __future__ import annotations

import hashlib
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pytest  # noqa: E402

from app.db import db, migrate  # noqa: E402
from techlab.storage_health import (  # noqa: E402
    OrphanScanError,
    scan_for_orphans,
)


@pytest.fixture()
def env(tmp_path, monkeypatch):
    monkeypatch.setenv("WORKCAM_BUSINESS_DB",
                       str(tmp_path / "orphan.db"))
    db_file = tmp_path / "orphan.db"
    migrate(db_file)
    store = tmp_path / "originals"
    store.mkdir(parents=True, exist_ok=True)

    def add_photo(photo_id: str, data: bytes,
                  register_row: bool = True,
                  write_bytes: bool = True,
                  row_sha: str | None = None) -> str:
        sha = row_sha or hashlib.sha256(data).hexdigest()
        if write_bytes:
            obj = store / sha[:2] / f"{sha}.jpg"
            obj.parent.mkdir(parents=True, exist_ok=True)
            obj.write_bytes(data)
        if register_row:
            with db() as conn:
                # the project row must exist (FK) - create once
                if conn.execute(
                    "SELECT 1 FROM mvp_projects WHERE "
                    "project_id = 'proj-1'").fetchone() is None:
                    conn.execute(
                        "INSERT INTO mvp_projects (project_id, "
                        "owner_token, name, description, "
                        "site_address, status, created_at, "
                        "updated_at, revision) "
                        "VALUES ('proj-1','tok','P','','',"
                        "'active',"
                        "'2026-11-29T09:00:00+00:00',"
                        "'2026-11-29T09:00:00+00:00',1)")
                conn.execute(
                    "INSERT INTO mvp_photos (photo_id, "
                    "project_id, idempotency_key, "
                    "original_sha256, "
                    "original_filename, mime_type, byte_size, "
                    "captured_at, received_at, created_at, "
                    "device_id) "
                    "VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                    (photo_id, "proj-1", f"ik-{photo_id}", sha,
                     f"{photo_id}.jpg",
                     "image/jpeg", len(data),
                     "2026-11-29T10:00:00+00:00",
                     "2026-11-29T10:00:01+00:00",
                     "2026-11-29T10:00:02+00:00", "dev"))
        return sha
        return sha

    return store, add_photo


class TestCleanStore:
    def test_consistent_store_scans_clean(self, env):
        store, add_photo = env
        add_photo("ph-1", b"\xff\xd8photo-one-bytes")
        add_photo("ph-2", b"\xff\xd8photo-two-bytes")
        with db() as conn:
            plan = scan_for_orphans(conn, store)
        assert plan.is_clean
        assert plan.register_bytes == []
        assert plan.flag_data_loss == []


class TestMissingOriginals:
    def test_row_without_bytes_is_flagged_data_loss(self, env):
        store, add_photo = env
        # row registered, bytes NEVER written
        add_photo("ph-gone", b"\xff\xd8lost", write_bytes=False)
        with db() as conn:
            plan = scan_for_orphans(conn, store)
        kinds = [f.kind for f in plan.findings]
        assert "missing_original" in kinds
        assert plan.flag_data_loss[0]["photo_id"] == "ph-gone"
        # NOTHING was recovered or fabricated
        assert plan.register_bytes == []

    def test_corrupted_bytes_are_detected_not_trusted(self, env):
        store, add_photo = env
        data = b"\xff\xd8real-original-content"
        sha = add_photo("ph-corrupt", data)
        # corrupt the stored bytes in place (disk rot)
        obj = store / sha[:2] / f"{sha}.jpg"
        obj.write_bytes(b"\xff\xd8TAMPERED-BYTES")
        with db() as conn:
            plan = scan_for_orphans(conn, store)
        loss = [f for f in plan.flag_data_loss
                if f["photo_id"] == "ph-corrupt"]
        assert loss and loss[0].get("corruption_detected")

    def test_row_with_wrong_digest_is_data_loss_never_a_fixup(
            self, env):
        store, add_photo = env
        # the row claims a digest that never matched the bytes
        add_photo("ph-wrong", b"\xff\xd8actual-bytes",
                  row_sha="ab" * 32)
        with db() as conn:
            plan = scan_for_orphans(conn, store)
        assert any(f.subject == "ph-wrong"
                   for f in plan.findings)
        assert plan.flag_data_loss, \
            "a digest mismatch MUST surface as data loss"


class TestUnregisteredBytes:
    def test_unregistered_bytes_propose_registration_never_deletion(
            self, env):
        store, add_photo = env
        sha = hashlib.sha256(b"\xff\xd8orphan-object").hexdigest()
        obj = store / sha[:2] / f"{sha}.jpg"
        obj.parent.mkdir(parents=True, exist_ok=True)
        obj.write_bytes(b"\xff\xd8orphan-object")
        # NO row references it

        before = obj.read_bytes()
        with db() as conn:
            plan = scan_for_orphans(conn, store)
        entry = plan.register_bytes[0]
        assert entry["sha256"] == sha
        assert entry["suggested_action"] == "register"
        assert "deletion may destroy" in entry["note"]

        # THE SCAN TOUCHED NOTHING: bytes identical, row absent
        assert obj.read_bytes() == before
        with db() as conn:
            n = conn.execute(
                "SELECT COUNT(*) AS c FROM mvp_photos WHERE "
                "original_sha256 = ?", (sha,)).fetchone()["c"]
        assert n == 0

    def test_all_object_files_are_examined(self, env):
        store, add_photo = env
        add_photo("ph-1", b"\xff\xd8one")
        for i in range(3):
            sha = hashlib.sha256(
                f"unreg-{i}".encode()).hexdigest()
            obj = store / sha[:2] / f"{sha}.jpg"
            obj.parent.mkdir(parents=True, exist_ok=True)
            obj.write_bytes(f"unreg-{i}".encode())
        with db() as conn:
            plan = scan_for_orphans(conn, store)
        assert len(plan.register_bytes) == 3


class TestDanglingReferences:
    def test_dangling_evidence_link_reported(self, env):
        """SCHEMA DISCOVERY: mvp_evidence_links has an FK to
        mvp_photos, so a dangling link cannot be CREATED through
        normal writes - the scan's value is POST-CORRUPTION
        recovery. Simulate the corrupted state on a bare
        connection (PRAGMA foreign_keys is a no-op inside the
        db() transaction wrapper - an honest SQLite rule)."""
        store, add_photo = env
        add_photo("ph-1", b"\xff\xd8one")
        from app.db import connect, _db_path
        conn = connect(_db_path())
        conn.execute("PRAGMA foreign_keys=OFF")
        conn.execute(
            "INSERT INTO mvp_evidence_links "
            "(evidence_link_id, photo_id, evidence_reference, "
            "evidence_type, original_sha256, "
            "verification_status, failure_reason, created_at) "
            "VALUES ('lnk-ghost','ph-missing','rec-x',"
            "'signature_manifest', ?, 'unverified', '', "
            "'2026-11-29T10:00:00+00:00')",
            ("cd" * 32,))
        conn.close()
        with db() as conn:
            plan = scan_for_orphans(conn, store)
        dangling = [f for f in plan.findings
                    if f.kind == "dangling_link"]
        assert dangling and dangling[0].subject == "lnk-ghost"

    def test_fk_schema_prevents_dangling_links_in_normal_writes(
            self, env):
        """The FIRST line of defense is the schema itself: the FK
        refuses a link to a missing photo at insert time."""
        store, add_photo = env
        add_photo("ph-1", b"\xff\xd8one")
        with db() as conn:
            with pytest.raises(Exception):
                conn.execute(
                    "INSERT INTO mvp_evidence_links "
                    "(evidence_link_id, photo_id, "
                    "evidence_reference, evidence_type, "
                    "original_sha256, verification_status, "
                    "failure_reason, created_at) "
                    "VALUES ('lnk-bad','ph-missing','rec-x',"
                    "'signature_manifest', ?, 'unverified', '', "
                    "'2026-11-29T10:00:00+00:00')",
                    ("cd" * 32,))

    def test_dangling_annotation_reported(self, env):
        store, add_photo = env
        add_photo("ph-1", b"\xff\xd8one")
        from app.db import connect, _db_path
        conn = connect(_db_path())
        conn.execute("PRAGMA foreign_keys=OFF")
        conn.execute(
            "INSERT INTO mvp_annotations "
            "(annotation_id, photo_id, owner_token, "
            "annotation_type, "
            "norm_x1, norm_y1, norm_x2, norm_y2, "
            "color_hex, stroke_width, text_content, "
            "z_order, is_active, created_at, updated_at) "
            "VALUES ('ann-ghost','ph-missing','tok','arrow',"
            "0.1,0.1,0.2,0.2,'#000000',2,'',0,1,"
            "'2026-11-29T10:00:00+00:00',"
            "'2026-11-29T10:00:00+00:00')")
        conn.close()
        with db() as conn:
            plan = scan_for_orphans(conn, store)
        dangling = [f for f in plan.findings
                    if f.kind == "dangling_annotation"]
        assert dangling and dangling[0].subject == "ann-ghost"


class TestScanSafety:
    def test_missing_store_root_is_a_named_refusal(self, tmp_path):
        with db() as conn:
            with pytest.raises(OrphanScanError) as ei:
                scan_for_orphans(conn,
                                 tmp_path / "does-not-exist")
        assert ei.value.reason == "store_root_missing"

    def test_scan_is_read_only_on_rows(self, env):
        """Even a fully orphaned store: the scan must not touch
        any DB row (photo/link/annotation counts unchanged)."""
        store, add_photo = env
        add_photo("ph-1", b"\xff\xd8one", write_bytes=False)
        with db() as conn:
            before = conn.execute(
                "SELECT COUNT(*) AS c FROM mvp_photos"
            ).fetchone()["c"]
        with db() as conn:
            scan_for_orphans(conn, store)
        with db() as conn:
            after = conn.execute(
                "SELECT COUNT(*) AS c FROM mvp_photos"
            ).fetchone()["c"]
        assert before == after == 1
