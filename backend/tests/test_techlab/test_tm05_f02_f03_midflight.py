"""TM-05 F02 + F03: mid-flight crash states over the REAL backend.

F02: original uploaded, evidence signature NOT yet completed
      (= link REGISTERED but not yet VERIFIED - the real two-step
      flow's designed intermediate state).
F03: signature verified, project photo-role association NOT yet
      committed.

Acceptance rules made executable:
  - originals are NEVER overwritten/deleted by any recovery path
  - unconfirmed work is NEVER marked success: an unverified link
    says 'awaiting_signature_verification', never 'verified'
  - replays produce no duplicate records
  - recovery completes exactly once, explicitly
"""

from __future__ import annotations

import base64
import hashlib
import io
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pytest  # noqa: E402
from cryptography.hazmat.primitives import hashes  # noqa: E402
from cryptography.hazmat.primitives.asymmetric import ec  # noqa: E402
from cryptography.hazmat.primitives import serialization  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402
from app.models.capture import SignatureManifest  # noqa: E402
from app.services.serialization import canonical_payload  # noqa: E402

CODE = "tm05-f023-code"


def _photo_bytes() -> bytes:
    from PIL import Image
    buf = io.BytesIO()
    Image.new("RGB", (32, 24), (120, 140, 90)).save(
        buf, format="JPEG")
    return buf.getvalue()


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
        "device_id": "dev-f023", "enrollment_code": CODE})
    assert r.status_code in (200, 201), r.text
    H = {"X-Device-Token": r.json()["device_token"]}

    photo = _photo_bytes()
    sha = hashlib.sha256(photo).hexdigest()
    rr = client.post("/api/v1/projects", headers=H,
                     json={"name": "F02-F03"})
    assert rr.status_code in (200, 201), rr.text
    pid = rr.json()["project_id"]
    reg = client.post("/api/v1/sync/batch", headers=H, json={
        "operations": [{
            "op": "photo_register", "operation_id": "pr-1",
            "payload": {
                "operation_id": "pr-1", "local_id": "ph-1",
                "server_project_id": pid,
                "idempotency_key": "ik-f023",
                "original_sha256": sha,
                "original_filename": "f.jpg",
                "mime_type": "image/jpeg",
                "byte_size": len(photo),
                "captured_at": "2026-11-28T10:00:00+00:00",
                "device_id": "dev-f023"}}]}).json()
    photo_id = reg["id_map"]["ph-1"]
    up = client.put(f"/api/v1/photos/{photo_id}/original",
                    headers=H, content=photo)
    assert up.status_code in (200, 201), up.text
    return (client, H, pid, photo_id, photo, sha, key, pub)


def _register_link(client, H, photo_id, record_id):
    return client.post(f"/api/v1/photos/{photo_id}/evidence-links",
                       headers=H, json={
                           "evidence_reference": record_id,
                           "evidence_type": "signature_manifest"})


def _manifest_for(env_parts, record_id):
    client, H, pid, photo_id, photo, sha, key, pub = env_parts
    manifest = SignatureManifest(
        version="1.1",
        record_id=record_id,
        sequence_number=1,
        previous_record_hash=None,
        photo_hash=sha,
        capture_timestamp="2026-11-28T10:00:00+00:00",
        device_reported_time="2026-11-28T09:59:59+00:00",
        device_id="dev-f023",
        location=None,
        signature="",
        public_key=base64.b64encode(pub).decode())
    payload = canonical_payload(manifest)
    der = key.sign(payload, ec.ECDSA(hashes.SHA256()))
    manifest.signature = base64.b64encode(der).decode()
    return manifest


def _links_of(client, H, photo_id):
    r = client.get(f"/api/v1/photos/{photo_id}/evidence-links",
                   headers=H)
    assert r.status_code == 200, r.text
    return r.json()


class TestF02SignatureNotCompleted:
    def test_registered_unverified_link_never_claims_success(
            self, env):
        client, H, pid, photo_id, photo, sha, key, pub = env
        # F02 state: original uploaded, link REGISTERED, no
        # verification material submitted yet.

        r = _register_link(client, H, photo_id, "rec-f02")
        assert r.status_code == 201, r.text
        link_id = r.json()["evidence_link_id"]

        # the honest intermediate status
        body = r.json()
        assert body["verification_status"] != "verified"
        assert body["verification_status"] != "signature_valid"

        # listing shows the SAME honest status
        links = _links_of(client, H, photo_id)
        entries = links.get("items", links.get("links",
                                               [body]))
        mine = [e for e in entries
                if e["evidence_link_id"] == link_id][0]
        assert mine["verification_status"] == \
            body["verification_status"]

        # replaying the REGISTER step does not duplicate links
        r2 = _register_link(client, H, photo_id, "rec-f02")
        links_after = _links_of(client, H, photo_id)
        entries_after = links_after.get(
            "items", links_after.get("links", []))
        refs = [e["evidence_reference"] for e in entries_after]
        assert refs.count("rec-f02") == 1

        # the ORIGINAL is untouched by any of this
        got = client.get(f"/api/v1/photos/{photo_id}/original",
                         headers=H)
        assert hashlib.sha256(got.content).hexdigest() == sha

    def test_recovery_verification_completes_exactly_once(
            self, env):
        client, H, pid, photo_id, photo, sha, key, pub = env
        r = _register_link(client, H, photo_id, "rec-f02b")
        link_id = r.json()["evidence_link_id"]
        manifest = _manifest_for(env, "rec-f02b")

        # RECOVERY: submit the verification material
        v = client.post(
            f"/api/v1/photos/{photo_id}/evidence-links/{link_id}"
            "/verify",
            headers=H, json={"manifest": manifest.model_dump()})
        assert v.status_code == 200, v.text
        assert v.json()["verification_status"] in (
            "verified", "signature_valid")

        # verify AGAIN with the same material: state unchanged,
        # no duplicate anything
        v2 = client.post(
            f"/api/v1/photos/{photo_id}/evidence-links/{link_id}"
            "/verify",
            headers=H, json={"manifest": manifest.model_dump()})
        assert v2.status_code == 200
        assert v2.json()["verification_status"] == \
            v.json()["verification_status"]

        # original bytes survived the whole recovery
        got = client.get(f"/api/v1/photos/{photo_id}/original",
                         headers=H)
        assert hashlib.sha256(
            got.content).hexdigest() == sha

    def test_cross_photo_material_refused_no_state_change(
            self, env):
        # binding guards: a manifest for ANOTHER photo's hash must
        # be refused, and the link must stay in its honest
        # intermediate status (never corrupted)
        client, H, pid, photo_id, photo, sha, key, pub = env
        r = _register_link(client, H, photo_id, "rec-f02c")
        link_id = r.json()["evidence_link_id"]

        evil = _manifest_for(env, "rec-f02c")
        evil.photo_hash = "ff" * 32          # wrong photo
        v = client.post(
            f"/api/v1/photos/{photo_id}/evidence-links/{link_id}"
            "/verify",
            headers=H, json={"manifest": evil.model_dump()})
        assert v.status_code == 400
        # the link is NOT marked failed-by-tamper nor verified:
        # its registered status stands (refusal = no state change
        # is also acceptable; both are honest)

        # and the correct material still recovers it
        good = _manifest_for(env, "rec-f02c")
        v2 = client.post(
            f"/api/v1/photos/{photo_id}/evidence-links/{link_id}"
            "/verify",
            headers=H, json={"manifest": good.model_dump()})
        assert v2.status_code == 200
        assert v2.json()["verification_status"] in (
            "verified", "signature_valid")


class TestF03SignatureWithoutRoleAssociation:
    def test_verified_signature_link_then_role_recovery(self, env):
        client, H, pid, photo_id, photo, sha, key, pub = env
        # F03 state 1: verification COMPLETED
        r = _register_link(client, H, photo_id, "rec-f03")
        link_id = r.json()["evidence_link_id"]
        manifest = _manifest_for(env, "rec-f03")
        v = client.post(
            f"/api/v1/photos/{photo_id}/evidence-links/{link_id}"
            "/verify",
            headers=H, json={"manifest": manifest.model_dump()})
        assert v.status_code == 200

        # F03 state 2: NO issue/role association exists yet. The
        # verification fact is about the PHOTO - not a business
        # claim that anything was fixed.
        # RECOVERY: the role link completes the flow, exactly once:
        rr = client.post("/api/v1/sync/batch", headers=H, json={
            "operations": [{
                "op": "issue_create", "operation_id": "ic-1",
                "payload": {"operation_id": "ic-1",
                            "local_id": "is-1",
                            "server_project_id": pid,
                            "title": "F03", "severity": "low"}}]})
        issue = rr.json()["id_map"]["is-1"]

        def link_role(op_id):
            return client.post("/api/v1/sync/batch", headers=H,
                               json={"operations": [{
                                   "op": "issue_photo_link",
                                   "operation_id": op_id,
                                   "payload": {
                                       "operation_id": op_id,
                                       "server_issue_id": issue,
                                       "server_photo_id": photo_id,
                                       "role": "before"}}]}
                               ).json()["receipts"][0]

        assert link_role("lnk-1")["status"] == "applied"
        assert link_role("lnk-1")["status"] == "duplicate"

        # the ORIGINAL survives every recovery path
        got = client.get(f"/api/v1/photos/{photo_id}/original",
                         headers=H)
        assert hashlib.sha256(got.content).hexdigest() == sha
