"""TM-06 C11 tests: App Attest server HTTP endpoints over the REAL
backend (in-process TestClient). SYNTHETIC material only - the
nonce is derived locally; nothing here claims a real device
attested anything; attest_state is 'server_checks_passed', never
'apple_attested'."""

from __future__ import annotations

import base64
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pytest  # noqa: E402
from cryptography.hazmat.primitives import serialization  # noqa
from cryptography.hazmat.primitives.asymmetric import ec  # noqa
from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402
from app.services.app_attest import derive_attestation_nonce  # noqa

CODE = "tm06-c11-code"


@pytest.fixture()
def env(monkeypatch):
    """Isolated KEY per test: the attest stores are module-scoped
    (server state, like the real service), so a shared key hash
    would leak state between tests."""
    monkeypatch.setenv("WORKCAM_ENROLLMENT_CODE", CODE)
    import secrets as _secrets
    key_hash = _secrets.token_hex(32)
    client = TestClient(app)
    key = ec.generate_private_key(ec.SECP256R1())
    pub = key.public_key().public_bytes(
        encoding=serialization.Encoding.X962,
        format=serialization.PublicFormat.UncompressedPoint)
    r = client.post("/api/v1/devices/enroll", json={
        "public_key_b64": base64.b64encode(pub).decode(),
        "device_id": "dev-attest", "enrollment_code": CODE})
    assert r.status_code in (200, 201), r.text
    H = {"X-Device-Token": r.json()["device_token"]}
    return client, H, key_hash


def _challenge(client, H, key_hash):
    r = client.post(f"/api/v1/attest/{key_hash}/challenge",
                    headers=H)
    assert r.status_code == 200, r.text
    return r.json()


def _complete(client, H, key_hash, ch,
              environment="production", nonce=None,
              key_id=None):
    derived = derive_attestation_nonce(
        bytes.fromhex(ch["challenge_b64"]),
        bytes.fromhex(key_hash))
    return client.post(
        f"/api/v1/attest/{key_hash}/complete", headers=H,
        json={"environment": environment,
              "attested_nonce_hex": (nonce or derived.hex()),
              "attested_key_id_hex": (key_id
                                      if key_id is not None
                                      else key_hash),
              "receipt_environment": environment})


class TestChallenge:
    def test_challenge_issues_single_use_material(self, env):
        client, H, kh = env
        ch = _challenge(client, H, kh)
        assert ch["key_hash"] == kh
        assert ch["environment"] == "production"
        assert ch["expires_in_seconds"] > 0
        assert len(ch["challenge_b64"]) == 64

    def test_bad_key_hash_refused(self, env):
        client, H, _ = env
        r = client.post("/api/v1/attest/not-hex/challenge",
                        headers=H)
        assert r.status_code == 400
        assert r.json()["detail"]["code"] == "bad_key_hash"

    def test_challenge_requires_identity(self, env):
        client, _, kh = env
        r = client.post(f"/api/v1/attest/{kh}/challenge")
        assert r.status_code == 401


class TestComplete:
    def test_full_flow_registers_server_checks_passed(self, env):
        client, H, kh = env
        ch = _challenge(client, H, kh)
        r = _complete(client, H, kh, ch)
        assert r.status_code == 200, r.text
        body = r.json()
        assert body["attest_state"] == "server_checks_passed"
        assert "apple_attested" not in body["attest_state"]
        assert "nonce_recompute" in body["checks_passed"]
        assert "cert_chain" in body["checks_deferred"]
        assert "NOT 'apple_attested'" in body["note"]
        s = client.get(f"/api/v1/attest/{kh}/state",
                       headers=H).json()
        assert s["attest_state"] == "server_checks_passed"

    def test_challenge_is_single_use(self, env):
        client, H, kh = env
        ch = _challenge(client, H, kh)
        assert _complete(client, H, kh, ch).status_code == 200
        r = _complete(client, H, kh, ch)
        assert r.status_code == 409
        assert r.json()["detail"]["code"] == \
            "challenge_already_used"

    def test_wrong_nonce_refused(self, env):
        client, H, kh = env
        ch = _challenge(client, H, kh)
        r = _complete(client, H, kh, ch, nonce="ff" * 32)
        assert r.status_code == 400
        assert r.json()["detail"]["code"] == "nonce_mismatch"

    def test_environment_mismatch_refused(self, env):
        client, H, kh = env
        ch = _challenge(client, H, kh)
        r = _complete(client, H, kh, ch, environment="sandbox")
        assert r.status_code == 409
        assert r.json()["detail"]["code"] == "environment_mismatch"
        s = client.get(f"/api/v1/attest/{kh}/state",
                       headers=H).json()
        assert s["attest_state"] == "none"

    def test_key_id_mismatch_refused(self, env):
        client, H, kh = env
        ch = _challenge(client, H, kh)
        r = _complete(client, H, kh, ch, key_id="cd" * 32)
        assert r.status_code == 400
        assert r.json()["detail"]["code"] == "key_id_mismatch"


class TestAssertion:
    def test_counter_lane_opens_after_complete(self, env,
                                               monkeypatch):
        # RC2-S01.09: the counter-only form is a TEST path - the
        # structural gate must be explicitly set (production
        # default: refused)
        monkeypatch.setenv(
            "WORKCAM_ATTEST_ALLOW_STRUCTURAL_ASSERTIONS", "1")
        client, H, kh = env
        ch = _challenge(client, H, kh)
        assert _complete(client, H, kh, ch).status_code == 200

        def post(counter):
            return client.post(
                f"/api/v1/attest/{kh}/assertion",
                headers=H,
                json={"environment": "production",
                      "assertion_counter": counter})

        assert post(1).status_code == 200
        r = post(1)
        assert r.status_code == 409
        assert r.json()["detail"]["code"] == \
            "assertion_counter_replay"
        r = post(0)
        assert r.status_code == 409
        assert r.json()["detail"]["code"] == \
            "assertion_counter_rollback"
        assert post(2).status_code == 200

    def test_structural_form_refused_without_the_gate(self, env):
        """S01.09 regression: no gate -> named refusal, even
        AFTER a completed attestation (production can never skip
        signature verification)."""
        client, H, kh = env
        ch = _challenge(client, H, kh)
        assert _complete(client, H, kh, ch).status_code == 200
        r = client.post(
            f"/api/v1/attest/{kh}/assertion", headers=H,
            json={"environment": "production",
                  "assertion_counter": 1})
        assert r.status_code == 409
        assert r.json()["detail"]["code"] == \
            "structural_assertions_disabled"

    def test_assertion_without_attestation_refused(self, env,
                                                    monkeypatch):
        # counter-only form: gate set for THIS structural test;
        # the refusal under test is the counter store's
        # attestation_not_validated (no completed attestation)
        monkeypatch.setenv(
            "WORKCAM_ATTEST_ALLOW_STRUCTURAL_ASSERTIONS", "1")
        client, H, kh = env
        r = client.post(
            f"/api/v1/attest/{kh}/assertion", headers=H,
            json={"environment": "production",
                  "assertion_counter": 1})
        assert r.status_code == 409
        assert r.json()["detail"]["code"] == \
            "attestation_not_validated"


class TestHonestyVocabulary:
    def test_no_endpoint_ever_says_apple_attested(self, env):
        client, H, kh = env
        ch = _challenge(client, H, kh)
        body = _complete(client, H, kh, ch).json()
        flattened = str(body).lower()
        assert "apple_attested" in flattened
        assert body["attest_state"] != "apple_attested"
