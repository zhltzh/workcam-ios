"""TM-06 A09: verifiable-relations walk tests over the REAL
schema (per-test isolated DB + store)."""

from __future__ import annotations

import hashlib
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pytest  # noqa: E402

from app.db import db, migrate  # noqa: E402
from techlab.storage_health.relations import (  # noqa: E402
    RelationWalkError,
    walk_project,
    walk_relations,
)


@pytest.fixture()
def env(tmp_path, monkeypatch):
    monkeypatch.setenv("WORKCAM_BUSINESS_DB",
                       str(tmp_path / "rel.db"))
    db_file = tmp_path / "rel.db"
    migrate(db_file)
    store = tmp_path / "originals"
    store.mkdir(parents=True, exist_ok=True)

    def project(pid: str = "proj-1"):
        with db() as conn:
            if conn.execute(
                "SELECT 1 FROM mvp_projects WHERE project_id = ?",
                (pid,)).fetchone() is None:
                conn.execute(
                    "INSERT INTO mvp_projects (project_id, "
                    "owner_token, name, description, site_address, "
                    "status, created_at, updated_at, revision) "
                    "VALUES (?,'tok','P','','','active',"
                    "'2026-11-29T09:00:00+00:00',"
                    "'2026-11-29T09:00:00+00:00',1)", (pid,))

    def photo(photo_id: str, data: bytes,
              write_bytes: bool = True) -> str:
        sha = hashlib.sha256(data).hexdigest()
        if write_bytes:
            obj = store / sha[:2] / f"{sha}.jpg"
            obj.parent.mkdir(parents=True, exist_ok=True)
            obj.write_bytes(data)
        project()
        with db() as conn:
            conn.execute(
                "INSERT INTO mvp_photos (photo_id, project_id, "
                "idempotency_key, original_sha256, "
                "original_filename, mime_type, byte_size, "
                "captured_at, received_at, created_at, device_id) "
                "VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                (photo_id, "proj-1", f"ik-{photo_id}", sha,
                 f"{photo_id}.jpg", "image/jpeg", len(data),
                 "2026-11-29T10:00:00+00:00",
                 "2026-11-29T10:00:01+00:00",
                 "2026-11-29T10:00:02+00:00", "dev"))
        return sha

    def derivative(photo_id: str, bound_sha: str,
                  deriv_id: str = "der-1") -> str:
        dsha = hashlib.sha256(
            f"derivative-of-{photo_id}".encode()).hexdigest()
        with db() as conn:
            conn.execute(
                "INSERT INTO mvp_derivatives (derivative_id, "
                "photo_id, owner_token, template_name, "
                "template_version, render_params_hash, "
                "original_sha256, derivative_sha256, image_width, "
                "image_height, created_at) "
                "VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                (deriv_id, photo_id, "tok", "field", "1",
                 "rph1", bound_sha, dsha, 100, 80,
                 "2026-11-29T11:00:00+00:00"))
        return dsha

    def evidence_link(photo_id: str, bound_sha: str,
                      link_id: str = "lnk-1"):
        with db() as conn:
            conn.execute(
                "INSERT INTO mvp_evidence_links (evidence_link_id, "
                "photo_id, evidence_reference, evidence_type, "
                "original_sha256, verification_status, "
                "failure_reason, created_at) "
                "VALUES (?,?,?,?,?,?,?,'2026-11-29T11:30:00+00:00')",
                (link_id, photo_id, f"rec-{link_id}",
                 "signature_manifest", bound_sha, "unverified", ""))

    return store, photo, derivative, evidence_link, project


class TestConsistentChain:
    def test_fully_consistent_photo_walks_clean(self, env):
        store, photo, derivative, evidence_link, project = env
        sha = photo("ph-1", b"\xff\xd8consistent-photo")
        derivative("ph-1", sha)
        evidence_link("ph-1", sha)
        with db() as conn:
            report = walk_relations(conn, "ph-1", store)
        assert report.is_consistent
        assert report.current_digest == sha


class TestFindings:
    def test_missing_original_bytes_flagged(self, env):
        store, photo, *_ = env
        photo("ph-gone", b"\xff\xd8bytes", write_bytes=False)
        with db() as conn:
            report = walk_relations(conn, "ph-gone", store)
        problems = [f.problem for f in report.findings]
        assert "bytes_missing" in problems

    def test_corrupted_original_flagged(self, env):
        store, photo, *_ = env
        data = b"\xff\xd8the-real-photo"
        sha = photo("ph-rot", data)
        obj = store / sha[:2] / f"{sha}.jpg"
        obj.write_bytes(b"\xff\xd8rotted")
        with db() as conn:
            report = walk_relations(conn, "ph-rot", store)
        problems = [f.problem for f in report.findings]
        assert "digest_mismatch" in problems

    def test_stale_derivative_binding_flagged_never_repaired(
            self, env):
        store, photo, derivative, *_ = env
        sha = photo("ph-1", b"\xff\xd8current-photo")
        # the derivative binds a STALE digest (corruption scenario:
        # a derivative row that drifted from its photo)
        derivative("ph-1", "ee" * 32, "der-stale")
        with db() as conn:
            report = walk_relations(conn, "ph-1", store)
        stale = [f for f in report.findings
                if f.problem == "stale_digest_binding"]
        assert stale and stale[0].relation == "derivative"
        # and NOTHING was repaired: the row still says what it said
        with db() as conn:
            row = conn.execute(
                "SELECT original_sha256 FROM mvp_derivatives "
                "WHERE derivative_id = 'der-stale'").fetchone()
        assert row["original_sha256"] == "ee" * 32

    def test_stale_evidence_binding_flagged(self, env):
        store, photo, _, evidence_link, _ = env
        sha = photo("ph-1", b"\xff\xd8photo")
        evidence_link("ph-1", "dd" * 32, "lnk-stale")
        with db() as conn:
            report = walk_relations(conn, "ph-1", store)
        stale = [f for f in report.findings
                 if f.relation == "evidence"]
        assert stale and stale[0].problem == "stale_digest_binding"


class TestProjectWalk:
    def test_project_walk_covers_every_photo(self, env):
        store, photo, *_ = env
        photo("ph-1", b"\xff\xd8one")
        photo("ph-2", b"\xff\xd8two")
        with db() as conn:
            reports = walk_project(conn, "proj-1", store)
        assert {r.photo_id for r in reports} == {"ph-1", "ph-2"}
        assert all(r.is_consistent for r in reports)


class TestRefusals:
    def test_unknown_photo_is_a_named_refusal(self, env):
        store, *_ = env
        with db() as conn:
            with pytest.raises(RelationWalkError) as ei:
                walk_relations(conn, "ghost", store)
        assert ei.value.reason == "photo_not_found"
