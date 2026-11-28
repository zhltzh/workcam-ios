"""TM-04 B08 (continuation slice): the FULL Before/Progress/After
role matrix over the REAL backend - replacement, withdrawal,
revert, and the CAS conflict contract, beyond the single-role case
pinned in test_win_hotfix.

Pins:
  1. all three roles coexist on one issue
  2. replacing a role WITHOUT the expected-previous key = typed
     photo_role_conflict (never a silent overwrite)
  3. replace WITH the right previous = applied; with a WRONG
     previous = typed refusal (the CAS two-sided gate)
  4. withdrawal (unlink) of the live photo = applied; withdrawal
     naming a non-live photo = rejected; relink afterwards reverts
     the role to that photo (the recorded undo path)
  5. the event log records the final role state in order
"""

from __future__ import annotations

import base64
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pytest  # noqa: E402
from cryptography.hazmat.primitives import serialization  # noqa: E402
from cryptography.hazmat.primitives.asymmetric import ec  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402

CODE = "tm04-b08-code"


@pytest.fixture()
def env(monkeypatch):
    monkeypatch.setenv("WORKCAM_ENROLLMENT_CODE", CODE)
    client = TestClient(app)
    key = ec.generate_private_key(ec.SECP256R1())
    pub = key.public_key().public_bytes(
        encoding=serialization.Encoding.X962,
        format=serialization.PublicFormat.UncompressedPoint)
    r = client.post("/api/v1/devices/enroll", json={
        "public_key_b64": base64.b64encode(pub).decode(),
        "device_id": "dev-b08", "enrollment_code": CODE})
    assert r.status_code in (200, 201), r.text
    H = {"X-Device-Token": r.json()["device_token"]}

    def batch(ops):
        rr = client.post("/api/v1/sync/batch", headers=H,
                         json={"operations": ops})
        assert rr.status_code in (200, 201), rr.text
        return rr.json()

    def project_op(i, name):
        return {"op": "project_create", "operation_id": f"pc-{i}",
                "payload": {"operation_id": f"pc-{i}",
                            "local_id": f"loc-{i}", "name": name}}

    pid = batch([project_op(1, "B08")])["id_map"]["loc-1"]

    photos = batch([
        {"op": "photo_register", "operation_id": f"pr-{i}",
         "payload": {
             "operation_id": f"pr-{i}", "local_id": f"ph-{i}",
             "server_project_id": pid,
             "idempotency_key": f"ik-b08-{i}",
             "original_sha256":
                 "a" * 64,
             "original_filename": f"{i}.jpg",
             "mime_type": "image/jpeg",
             "byte_size": 100,
             "captured_at": "2026-11-28T00:00:00+00:00",
             "device_id": "dev-b08"}}
        for i in range(4)])["id_map"]

    issue = batch([{
        "op": "issue_create", "operation_id": "ic-1",
        "payload": {"operation_id": "ic-1", "local_id": "is-1",
                    "server_project_id": pid,
                    "title": "role matrix", "severity": "low"}}]
    )["id_map"]["is-1"]
    return client, H, batch, photos, issue


def _link(batch, photos, issue, key, photo, role, previous=None):
    payload = {"operation_id": key, "server_issue_id": issue,
               "server_photo_id": photos[photo], "role": role}
    if previous is not None:
        payload["expected_previous_photo_id"] = photos[previous]
    return batch([{"op": "issue_photo_link", "operation_id": key,
                   "payload": payload}])["receipts"][0]


def _unlink(batch, photos, issue, key, photo, role):
    return batch([{"op": "issue_photo_unlink",
                   "operation_id": key,
                   "payload": {
                       "operation_id": key,
                       "server_issue_id": issue,
                       "server_photo_id": photos[photo],
                       "role": role}}])["receipts"][0]


class TestRoleMatrix:
    def test_all_three_roles_coexist(self, env):
        client, H, batch, photos, issue = env
        assert _link(batch, photos, issue, "b1", "ph-0",
                    "before")["status"] == "applied"
        assert _link(batch, photos, issue, "p1", "ph-1",
                    "progress")["status"] == "applied"
        assert _link(batch, photos, issue, "a1", "ph-2",
                    "after")["status"] == "applied"
        r = client.get(f"/api/v1/issues/{issue}", headers=H)
        roles = {p["role"]: p["photo_id"] for p in r.json()["photos"]}
        assert roles == {"before": photos["ph-0"],
                         "progress": photos["ph-1"],
                         "after": photos["ph-2"]}

    def test_replace_without_previous_is_typed_conflict(self, env):
        client, H, batch, photos, issue = env
        _link(batch, photos, issue, "b1", "ph-0", "before")
        # second link to the same role, no CAS key: refused by name
        rec = _link(batch, photos, issue, "b2", "ph-1", "before")
        assert rec["error"]["code"] == "photo_role_conflict"

    def test_replace_with_right_previous_applies_wrong_refuses(
            self, env):
        client, H, batch, photos, issue = env
        _link(batch, photos, issue, "b1", "ph-0", "before")
        # wrong previous: typed refusal
        rec = _link(batch, photos, issue, "b2", "ph-1", "before",
                    previous="ph-3")
        assert rec["error"]["code"] == "photo_role_conflict"
        # right previous: applied
        rec = _link(batch, photos, issue, "b3", "ph-1", "before",
                    previous="ph-0")
        assert rec["status"] == "applied"
        r = client.get(f"/api/v1/issues/{issue}", headers=H)
        roles = {p["role"]: p["photo_id"] for p in r.json()["photos"]}
        assert roles["before"] == photos["ph-1"]

    def test_withdraw_revert_and_withdraw_of_non_live(self, env):
        client, H, batch, photos, issue = env
        _link(batch, photos, issue, "b1", "ph-0", "before")
        # withdrawal of a photo that is NOT live in the role
        rec = _unlink(batch, photos, issue, "u-stale", "ph-1",
                      "before")
        assert rec["status"] == "rejected"
        # withdrawal of the live photo: applied
        rec = _unlink(batch, photos, issue, "u-live", "ph-0",
                      "before")
        assert rec["status"] == "applied"
        r = client.get(f"/api/v1/issues/{issue}", headers=H)
        assert r.json()["photos"] == []
        # revert: relinking restores the role (the recorded undo)
        rec = _link(batch, photos, issue, "b-again", "ph-0",
                    "before")
        assert rec["status"] == "applied"
        r = client.get(f"/api/v1/issues/{issue}", headers=H)
        assert {p["role"] for p in r.json()["photos"]} == {"before"}

    def test_event_log_records_final_role_state(self, env):
        client, H, batch, photos, issue = env
        _link(batch, photos, issue, "b1", "ph-0", "before")
        _link(batch, photos, issue, "p1", "ph-1", "progress")
        _unlink(batch, photos, issue, "u1", "ph-0", "before")
        events = client.get(
            "/api/v1/sync/events?entity_type=issue&include_state=true",
            headers=H).json()["items"]
        state = events[-1]["state"]["photos"]
        # only progress remains after the before-withdrawal
        assert state == [{"photo_id": photos["ph-1"],
                          "role": "progress"}]
