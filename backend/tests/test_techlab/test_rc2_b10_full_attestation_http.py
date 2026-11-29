"""WINDOWS-FINAL-RC2 B10: full-logic attestation endpoint tests.

End-to-end over REAL HTTP: a SYNTHETIC trust root is configured
via the environment (exactly how production installs the real
Apple root), the full CBOR attestation object is submitted and
every Apple-official verification step runs server-side; the
signed assertion form verifies under the attested key. The
honesty invariants ride along: the persisted state stays
server_checks_passed - completing the LOGIC is never described
as a device attestation.
"""

from __future__ import annotations

import base64
import hashlib
import secrets
import struct
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pytest  # noqa: E402
from cryptography import x509  # noqa: E402
from cryptography.hazmat.primitives import hashes, serialization  # noqa: E402
from cryptography.hazmat.primitives.asymmetric import ec  # noqa: E402
from cryptography.x509.oid import NameOID  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402
from app.services.attest_verification import (  # noqa: E402
    OID_APPLE_APP_ID,
    OID_APPLE_NONCE,
    cbor_decode,
)
from tests.test_attest_verification import (  # noqa: E402
    _ca,
    _ext,
    _issued,
    cbor_enc,
)

CODE = "rc2-b10-code"
NOW = datetime(2026, 11, 29, tzinfo=timezone.utc)
APP_ID = "TEAMB10.com.example.workcam"


def _pub_b64(key) -> str:
    return base64.b64encode(
        key.public_key().public_bytes(
            serialization.Encoding.X962,
            serialization.PublicFormat.UncompressedPoint)).decode()


def _build_world():
    """Synthetic trust world: root -> intermediate -> (leaf is
    rebuilt per challenge). The attested key is FIXED per world so
    the key hash is stable across the challenge/attestation
    lifecycle."""
    att_key = ec.generate_private_key(ec.SECP256R1())
    point = att_key.public_key().public_bytes(
        serialization.Encoding.X962,
        serialization.PublicFormat.CompressedPoint)
    key_hash = hashlib.sha256(point).hexdigest()

    root_cert, root_key = _ca("Synthetic B10 Root")
    inter_cert, inter_key = _issued("B10 Inter", root_cert,
                                     root_key)
    return {
        "att_key": att_key,
        "key_hash": key_hash,
        "root_pem": root_cert.public_bytes(
            serialization.Encoding.PEM),
        "root_cert": root_cert,
        "root_key": root_key,
        "inter_cert": inter_cert,
        "inter_key": inter_key,
    }


def _rebuild_attestation(world: dict, challenge: bytes) -> bytes:
    """Rebuild the CBOR attestation object bound to THIS challenge
    (nonce = SHA-256(challenge || key_hash)), re-signed under the
    WORLD's root+intermediate so the configured trust root
    actually verifies the chain."""
    kh = bytes.fromhex(world["key_hash"])
    nonce = hashlib.sha256(challenge + kh).digest()
    leaf_cert, _ = _issued(
        "B10 Leaf", world["inter_cert"], world["inter_key"],
        key=world["att_key"],
        extra_extensions=[
            (_ext(OID_APPLE_NONCE, nonce), False),
            (_ext(OID_APPLE_APP_ID, APP_ID.encode()), False),
        ])
    return cbor_enc({
        "fmt": "apple-appattest",
        "attStmt": {
            "x5c": [
                leaf_cert.public_bytes(
                    serialization.Encoding.DER),
                world["inter_cert"].public_bytes(
                    serialization.Encoding.DER),
            ],
            "nonce": nonce,
        },
    })


def _get_challenge(client, H, kh) -> bytes:
    r = client.post(f"/api/v1/attest/{kh}/challenge",
                    headers=H)
    assert r.status_code == 200, r.text
    return bytes.fromhex(r.json()["challenge_b64"])


@pytest.fixture()
def full_env(monkeypatch):
    """Enrolled device + synthetic trust root configured via the
    environment (the production mechanism, test material).

    RC2-S01 DOUBLE-KEY SEMANTICS: the enrolled device key (photo
    signing) and the attested key are DIFFERENT keys - exactly
    like a real device, where the App Attest key is never the
    CryptoKit key registered at enroll time. The test proves the
    server verifies assertions under the ATTESTED key.
    """
    monkeypatch.setenv("WORKCAM_ENROLLMENT_CODE", CODE)
    world = _build_world()
    monkeypatch.setenv("WORKCAM_ATTEST_ROOT_PEM",
                       world["root_pem"].decode("utf-8"))
    monkeypatch.setenv("WORKCAM_ATTEST_APP_ID", APP_ID)

    client = TestClient(app)
    photo_key = ec.generate_private_key(ec.SECP256R1())  # DIFFERENT key
    r = client.post("/api/v1/devices/enroll", json={
        "public_key_b64": _pub_b64(photo_key),
        "device_id": "dev-b10",
        "enrollment_code": CODE})
    assert r.status_code in (200, 201), r.text
    H = {"X-Device-Token": r.json()["device_token"]}
    world["photo_key"] = photo_key
    return client, H, world, photo_key


class TestTrustRootConfiguration:
    def test_unconfigured_root_is_a_named_refusal(
            self, monkeypatch):
        monkeypatch.setenv("WORKCAM_ENROLLMENT_CODE", CODE)
        monkeypatch.delenv("WORKCAM_ATTEST_ROOT_PEM",
                           raising=False)
        client = TestClient(app)
        key = ec.generate_private_key(ec.SECP256R1())
        r = client.post("/api/v1/devices/enroll", json={
            "public_key_b64": _pub_b64(key),
            "device_id": "dev-noroot",
            "enrollment_code": CODE})
        H = {"X-Device-Token": r.json()["device_token"]}
        rr = client.post(
            "/api/v1/attest/" + "ab" * 32 + "/attestation",
            headers=H,
            json={"environment": "production",
                  "attestation_object_b64": base64.b64encode(
                      b"whatever").decode()})
        assert rr.status_code == 409
        assert rr.json()["detail"]["code"] == \
            "trust_root_not_configured"


class TestFullAttestationEndpoint:
    def test_full_flow_over_http_with_synthetic_root(
            self, full_env):
        client, H, world, key = full_env
        kh = world["key_hash"]
        challenge = _get_challenge(client, H, kh)
        obj = _rebuild_attestation(world, challenge)

        rr = client.post(
            f"/api/v1/attest/{kh}/attestation", headers=H,
            json={"environment": "production",
                  "attestation_object_b64": base64.b64encode(
                      obj).decode()})
        assert rr.status_code == 200, rr.text
        body = rr.json()
        assert body["attest_state"] == "server_checks_passed"
        for step in ("attestation_parsed", "cert_chain",
                     "nonce_object", "nonce_leaf", "app_id",
                     "key_id"):
            assert step in body["checks_passed"], body
        assert "NOT 'apple_attested'" in body["note"]

        # state persists the raw object + the step list
        st = client.get(f"/api/v1/attest/{kh}/state",
                        headers=H).json()
        assert st["has_attestation_object"] is True
        assert "cert_chain" in st["verified_checks"]

    def test_attestation_is_single_use(self, full_env):
        client, H, world, key = full_env
        kh = world["key_hash"]
        challenge = _get_challenge(client, H, kh)
        obj = _rebuild_attestation(world, challenge)
        payload = {"environment": "production",
                   "attestation_object_b64": base64.b64encode(
                       obj).decode()}
        first = client.post(f"/api/v1/attest/{kh}/attestation",
                            headers=H, json=payload)
        assert first.status_code == 200, first.text
        replay = client.post(f"/api/v1/attest/{kh}/attestation",
                             headers=H, json=payload)
        assert replay.status_code == 409
        assert replay.json()["detail"]["code"] == \
            "challenge_already_used"

    def test_downgrade_attack_refused_by_name(self, full_env):
        client, H, world, key = full_env
        kh = world["key_hash"]
        challenge = _get_challenge(client, H, kh)
        obj = cbor_decode(_rebuild_attestation(world,
                                               challenge))
        obj["fmt"] = "webauthn"          # downgrade attack
        evil = cbor_enc(obj)
        rr = client.post(
            f"/api/v1/attest/{kh}/attestation", headers=H,
            json={"environment": "production",
                  "attestation_object_b64": base64.b64encode(
                      evil).decode()})
        assert rr.status_code == 400
        assert rr.json()["detail"]["code"] == "bad_fmt"

    def test_bad_base64_refused(self, full_env):
        client, H, world, key = full_env
        kh = world["key_hash"]
        _get_challenge(client, H, kh)
        rr = client.post(
            f"/api/v1/attest/{kh}/attestation", headers=H,
            json={"environment": "production",
                  "attestation_object_b64": "!!!not-base64!!!"})
        assert rr.status_code == 400
        assert rr.json()["detail"]["code"] == \
            "bad_attestation_object"

    def test_wrong_nonce_refused_over_http(self, full_env):
        # a DIFFERENT challenge's nonce: leaf extension mismatch
        client, H, world, key = full_env
        kh = world["key_hash"]
        _get_challenge(client, H, kh)          # consumed later
        obj = _rebuild_attestation(
            world, secrets.token_bytes(32))   # wrong challenge
        rr = client.post(
            f"/api/v1/attest/{kh}/attestation", headers=H,
            json={"environment": "production",
                  "attestation_object_b64": base64.b64encode(
                      obj).decode()})
        assert rr.status_code in (400, 409)
        assert rr.json()["detail"]["code"] in (
            "object_mismatch", "leaf_extension_mismatch",
            "nonce_mismatch")


class TestSignedAssertionEndpoint:
    def _open_lane(self, client, H, world):
        kh = world["key_hash"]
        challenge = _get_challenge(client, H, kh)
        rr = client.post(
            f"/api/v1/attest/{kh}/attestation", headers=H,
            json={"environment": "production",
                  "attestation_object_b64": base64.b64encode(
                      _rebuild_attestation(world,
                                            challenge)).decode()})
        assert rr.status_code == 200, rr.text
        return kh

    def test_full_signed_assertion_accepted(self, full_env):
        client, H, world, key = full_env
        kh = self._open_lane(client, H, world)

        auth = bytes.fromhex(kh) + struct.pack(">I", 1)
        client_data = b'{"challenge":"x"}'
        message = auth + hashlib.sha256(client_data).digest()
        sig = world["att_key"].sign(
            message, ec.ECDSA(hashes.SHA256()))
        ar = client.post(
            f"/api/v1/attest/{kh}/assertion", headers=H,
            json={"environment": "production",
                  "assertion_counter": 0,  # ignored in full form
                  "authenticator_data_b64": base64.b64encode(
                      auth).decode(),
                  "client_data_b64": base64.b64encode(
                      client_data).decode(),
                  "signature_b64": base64.b64encode(
                      sig).decode()})
        assert ar.status_code == 200, ar.text
        body = ar.json()
        assert body["signature_verified"] is True
        assert body["accepted_counter"] == 1

    def test_tampered_assertion_signature_refused(self,
                                                   full_env):
        client, H, world, key = full_env
        kh = self._open_lane(client, H, world)

        auth = bytes.fromhex(kh) + struct.pack(">I", 2)
        client_data = b"{}"
        sig = bytearray(world["att_key"].sign(
            auth + hashlib.sha256(client_data).digest(),
            ec.ECDSA(hashes.SHA256())))
        sig[-1] ^= 0xFF
        ar = client.post(
            f"/api/v1/attest/{kh}/assertion", headers=H,
            json={"environment": "production",
                  "assertion_counter": 0,
                  "authenticator_data_b64": base64.b64encode(
                      auth).decode(),
                  "client_data_b64": base64.b64encode(
                      client_data).decode(),
                  "signature_b64": base64.b64encode(
                      bytes(sig)).decode()})
        assert ar.status_code == 409
        assert ar.json()["detail"]["code"] == "signature_invalid"

    def test_assertion_key_id_mismatch_refused(self, full_env):
        client, H, world, key = full_env
        kh = self._open_lane(client, H, world)

        wrong_id = b"\xee" * 32 + struct.pack(">I", 1)
        client_data = b"{}"
        sig = world["att_key"].sign(
            wrong_id + hashlib.sha256(client_data).digest(),
            ec.ECDSA(hashes.SHA256()))
        ar = client.post(
            f"/api/v1/attest/{kh}/assertion", headers=H,
            json={"environment": "production",
                  "assertion_counter": 0,
                  "authenticator_data_b64": base64.b64encode(
                      wrong_id).decode(),
                  "client_data_b64": base64.b64encode(
                      client_data).decode(),
                  "signature_b64": base64.b64encode(
                      sig).decode()})
        assert ar.status_code == 400
        assert ar.json()["detail"]["code"] == \
            "assertion_key_id_mismatch"

    def test_incomplete_full_form_refused(self, full_env):
        client, H, world, key = full_env
        kh = self._open_lane(client, H, world)
        ar = client.post(
            f"/api/v1/attest/{kh}/assertion", headers=H,
            json={"environment": "production",
                  "assertion_counter": 0,
                  "signature_b64": base64.b64encode(
                      b"only-sig").decode()})
        assert ar.status_code == 400
        assert ar.json()["detail"]["code"] == \
            "incomplete_assertion_form"

    def test_structural_counter_form_gated_off_by_default(self,
                                                          full_env):
        """S01.09: the counter-only form is a TEST path. Without
        the explicit gate it is REFUSED - production can never
        skip signature verification."""
        client, H, world, photo_key = full_env
        kh = self._open_lane(client, H, world)
        ar = client.post(
            f"/api/v1/attest/{kh}/assertion", headers=H,
            json={"environment": "production",
                  "assertion_counter": 5})
        assert ar.status_code == 409
        assert ar.json()["detail"]["code"] == \
            "structural_assertions_disabled"

    def test_structural_counter_form_works_with_the_test_gate(
            self, full_env, monkeypatch):
        client, H, world, photo_key = full_env
        monkeypatch.setenv(
            "WORKCAM_ATTEST_ALLOW_STRUCTURAL_ASSERTIONS", "1")
        kh = self._open_lane(client, H, world)
        ar = client.post(
            f"/api/v1/attest/{kh}/assertion", headers=H,
            json={"environment": "production",
                  "assertion_counter": 5})
        assert ar.status_code == 200
        body = ar.json()
        assert body["signature_verified"] is False
        assert "structural test form" in body["note"]
        assert body["accepted_counter"] == 5

    def test_attested_key_is_not_the_enrolled_key(self, full_env):
        """THE double-key proof: the assertion signs with the
        ATTESTED key (not the enrolled photo key). Under the
        sprint-2 code this endpoint read the ENROLLED key - which
        would have failed here and would fail on any real device.
        With the fix it passes, proving verification uses the
        chain-derived key."""
        client, H, world, photo_key = full_env
        kh = self._open_lane(client, H, world)

        # the two keys are genuinely different
        att_point = world["att_key"].public_key().public_bytes(
            serialization.Encoding.X962,
            serialization.PublicFormat.UncompressedPoint)
        photo_point = photo_key.public_key().public_bytes(
            serialization.Encoding.X962,
            serialization.PublicFormat.UncompressedPoint)
        assert att_point != photo_point

        auth = bytes.fromhex(kh) + struct.pack(">I", 1)
        client_data = b"{}"
        sig = world["att_key"].sign(
            auth + hashlib.sha256(client_data).digest(),
            ec.ECDSA(hashes.SHA256()))
        ar = client.post(
            f"/api/v1/attest/{kh}/assertion", headers=H,
            json={"environment": "production",
                  "assertion_counter": 0,
                  "authenticator_data_b64": base64.b64encode(
                      auth).decode(),
                  "client_data_b64": base64.b64encode(
                      client_data).decode(),
                  "signature_b64": base64.b64encode(
                      sig).decode()})
        assert ar.status_code == 200, ar.text
        assert ar.json()["signature_verified"] is True

    def test_photo_key_signature_is_rejected_for_assertions(
            self, full_env):
        """Signing the assertion with the ENROLLED photo key must
        FAIL: that key never attested anything. This is the exact
        production failure mode the sprint-2 fixture hid."""
        client, H, world, photo_key = full_env
        kh = self._open_lane(client, H, world)

        auth = bytes.fromhex(kh) + struct.pack(">I", 1)
        client_data = b"{}"
        sig = photo_key.sign(          # WRONG key on purpose
            auth + hashlib.sha256(client_data).digest(),
            ec.ECDSA(hashes.SHA256()))
        ar = client.post(
            f"/api/v1/attest/{kh}/assertion", headers=H,
            json={"environment": "production",
                  "assertion_counter": 0,
                  "authenticator_data_b64": base64.b64encode(
                      auth).decode(),
                  "client_data_b64": base64.b64encode(
                      client_data).decode(),
                  "signature_b64": base64.b64encode(
                      sig).decode()})
        assert ar.status_code == 409
        assert ar.json()["detail"]["code"] == "signature_invalid"

    def test_full_form_without_attestation_refused(self,
                                                    full_env):
        """No completed attestation -> the attested key is
        unknowable (it exists only in the chain) -> refuse."""
        client, H, world, photo_key = full_env
        kh = world["key_hash"]
        auth = bytes.fromhex(kh) + struct.pack(">I", 1)
        client_data = b"{}"
        sig = world["att_key"].sign(
            auth + hashlib.sha256(client_data).digest(),
            ec.ECDSA(hashes.SHA256()))
        ar = client.post(
            f"/api/v1/attest/{kh}/assertion", headers=H,
            json={"environment": "production",
                  "assertion_counter": 0,
                  "authenticator_data_b64": base64.b64encode(
                      auth).decode(),
                  "client_data_b64": base64.b64encode(
                      client_data).decode(),
                  "signature_b64": base64.b64encode(
                      sig).decode()})
        assert ar.status_code == 409
        assert ar.json()["detail"]["code"] == \
            "attestation_not_validated"
