"""RC2-SPRINT-03 S01.06/07/08: double-key binding candidate
tests + the three independent verification chains.

Chain separation (S01.08) - proven in ONE suite:
  1. photo-signature chain: v1.1 manifest signed by the ENROLLED
     photo key verifies through the STABLE service - and keeps
     verifying after the binding exists (binding changes nothing
     about photo-signature verification)
  2. App Attest chain: /attestation-verified object + assertion
     under the ATTESTD key (independent of the photo key)
  3. binding chain: an attested-key assertion over the photo-key
     commitment - the ONLY place the two keys meet

All material synthetic; candidacy vocabulary enforced everywhere.
"""

from __future__ import annotations

import base64
import hashlib
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pytest  # noqa: E402
from cryptography.hazmat.primitives import hashes, serialization  # noqa: E402
from cryptography.hazmat.primitives.asymmetric import ec  # noqa: E402

from app.db import db, migrate  # noqa: E402
from app.services.serialization import canonical_payload  # noqa: E402
from app.services.signature import verify_ecdsa_signature  # noqa: E402
from app.models.capture import SignatureManifest  # noqa: E402
from techlab.key_binding import (  # noqa: E402
    BindingError,
    binding_client_data,
    lookup_binding,
    record_binding,
    revoke_binding,
    verify_binding,
)


def _pub_b64(key) -> str:
    return base64.b64encode(
        key.public_key().public_bytes(
            serialization.Encoding.X962,
            serialization.PublicFormat.UncompressedPoint)).decode()


def _key_hash(key) -> str:
    point = key.public_key().public_bytes(
        serialization.Encoding.X962,
        serialization.PublicFormat.CompressedPoint)
    return hashlib.sha256(point).hexdigest()


@pytest.fixture()
def conn_db(tmp_path, monkeypatch):
    monkeypatch.setenv("WORKCAM_BUSINESS_DB",
                       str(tmp_path / "binding.db"))
    db_file = tmp_path / "binding.db"
    migrate(db_file)
    with db() as conn:
        yield conn


@pytest.fixture(scope="module")
def keys():
    return {
        "photo": ec.generate_private_key(ec.SECP256R1()),
        "attested": ec.generate_private_key(ec.SECP256R1()),
    }


class TestThreeIndependentChains:
    def test_photo_chain_unaffected_by_binding(self, keys):
        """Chain 1: photo-signature verification through the
        STABLE service - the binding must be irrelevant to it."""
        m = SignatureManifest(
            version="1.1", record_id="rec-3chain",
            sequence_number=1, previous_record_hash=None,
            photo_hash="ab" * 32,
            capture_timestamp="2026-11-29T12:00:00+00:00",
            device_reported_time="2026-11-29T11:59:59+00:00",
            device_id="dev-3chain", location=None,
            signature="", public_key="")
        payload = canonical_payload(m)
        der = keys["photo"].sign(payload,
                                 ec.ECDSA(hashes.SHA256()))
        signed = m.model_copy(update={
            "signature": base64.b64encode(der).decode(),
            "public_key": _pub_b64(keys["photo"])})
        assert verify_ecdsa_signature(signed)

    def test_attestation_chain_independent_of_photo_key(self,
                                                        keys):
        """Chain 2: assertion under the ATTESTD key - the photo
        key plays NO role here."""
        kh = _key_hash(keys["attested"])
        auth = bytes.fromhex(kh) + struct.pack(">I", 1)
        client_data = b"{}"
        message = auth + hashlib.sha256(client_data).digest()
        sig = keys["attested"].sign(
            message, ec.ECDSA(hashes.SHA256()))
        # direct logic-level verification (endpoint covers HTTP)
        from app.services.attest_verification import (
            parse_authenticator_data,
            verify_assertion_signature)
        parsed = parse_authenticator_data(auth)
        assert parsed.key_id.hex() == kh
        verify_assertion_signature(
            auth, client_data, sig,
            keys["attested"].public_key())
        # and the PHOTO key cannot verify it
        with pytest.raises(Exception):
            keys["photo"].public_key().verify(
                sig, message, ec.ECDSA(hashes.SHA256()))

    def test_binding_chain_ties_them_honestly(self, keys):
        """Chain 3: the binding - an attested-key assertion over
        the photo-key commitment. The result names what it does
        AND does not prove."""
        kh = _key_hash(keys["attested"])
        photo_pub = _pub_b64(keys["photo"])
        challenge = "a1b2c3d4e5f60718" * 2
        client_data = binding_client_data(photo_pub, challenge)
        auth = bytes.fromhex(kh) + struct.pack(">I", 1)
        message = auth + hashlib.sha256(client_data).digest()
        sig = keys["attested"].sign(
            message, ec.ECDSA(hashes.SHA256()))
        result = verify_binding(
            auth_data=auth, client_data=client_data,
            signature=sig,
            attested_key=keys["attested"].public_key(),
            expected_photo_key_pub_b64=photo_pub,
            expected_challenge_hex=challenge,
            expected_key_hash_hex=kh)
        assert result["verdict"] == "binding_logic_passed"
        # the claim boundaries are IN the result
        assert "does_NOT_prove" in result
        assert "hardware origin" in result["does_NOT_prove"]


class TestBindingVerification:
    def _material(self, keys, **over):
        kh = _key_hash(keys["attested"])
        photo_pub = _pub_b64(keys["photo"])
        challenge = over.get("challenge", "00ff" * 8)
        client_data = binding_client_data(
            over.get("photo_pub", photo_pub), challenge)
        auth = bytes.fromhex(kh) + struct.pack(">I", 1)
        message = auth + hashlib.sha256(client_data).digest()
        sig = keys["attested"].sign(
            message, ec.ECDSA(hashes.SHA256()))
        return (auth, client_data, sig, kh, photo_pub,
                challenge)

    def test_wrong_binding_type_refused(self, keys):
        auth, _, sig, kh, photo_pub, challenge = \
            self._material(keys)
        generic = b'{"anything":"else"}'
        with pytest.raises(BindingError) as ei:
            verify_binding(
                auth, generic, sig,
                keys["attested"].public_key(),
                photo_pub, challenge, kh)
        assert ei.value.reason == "wrong_binding_type"

    def test_photo_key_mismatch_refused(self, keys):
        auth, client_data, sig, kh, photo_pub, challenge = \
            self._material(keys)
        other = _pub_b64(ec.generate_private_key(
            ec.SECP256R1()))
        with pytest.raises(BindingError) as ei:
            verify_binding(
                auth, client_data, sig,
                keys["attested"].public_key(),
                other, challenge, kh)   # enrolled key mismatch
        assert ei.value.reason == "photo_key_mismatch"

    def test_challenge_mismatch_refused(self, keys):
        auth, client_data, sig, kh, photo_pub, _ = \
            self._material(keys)
        with pytest.raises(BindingError) as ei:
            verify_binding(
                auth, client_data, sig,
                keys["attested"].public_key(),
                photo_pub, "deadbeef" * 4, kh)
        assert ei.value.reason == "challenge_mismatch"

    def test_signed_by_photo_key_refused(self, keys):
        """THE S01 red line: a photo-key signature over the
        binding is NOT an attested-key assertion - refused."""
        auth, client_data, _, kh, photo_pub, challenge = \
            self._material(keys)
        message = auth + hashlib.sha256(client_data).digest()
        wrong_sig = keys["photo"].sign(      # WRONG key
            message, ec.ECDSA(hashes.SHA256()))
        with pytest.raises(Exception):
            verify_binding(
                auth, client_data, wrong_sig,
                keys["attested"].public_key(),
                photo_pub, challenge, kh)

    def test_key_id_mismatch_refused(self, keys):
        auth, client_data, sig, kh, photo_pub, challenge = \
            self._material(keys)
        with pytest.raises(BindingError) as ei:
            verify_binding(
                auth, client_data, sig,
                keys["attested"].public_key(),
                photo_pub, challenge,
                "ee" * 32)      # wrong key-hash expectation
        assert ei.value.reason == "assertion_key_id_mismatch"


class TestBindingLifecycle:
    def test_bind_rebind_revoke_history(self, conn_db, keys):
        conn = conn_db
        token = "tok-1"
        photo_pub = _pub_b64(keys["photo"])
        attested_hash = _key_hash(keys["attested"])

        # bind
        r1 = record_binding(
            device_token=token, photo_key_pub_b64=photo_pub,
            attested_key_hash=attested_hash,
            server_challenge_hex="0102" * 8,
            bound_at="2026-11-29T12:00:00+00:00", conn=conn)
        assert r1.binding_state == "candidate_bound"

        # re-bind (refresh): same pair, new challenge - idempotent
        r2 = record_binding(
            device_token=token, photo_key_pub_b64=photo_pub,
            attested_key_hash=attested_hash,
            server_challenge_hex="0304" * 8,
            bound_at="2026-11-29T12:30:00+00:00", conn=conn)
        history = lookup_binding(token, conn)
        assert len(history) == 1        # refreshed, not duplicated
        assert history[0]["server_challenge_hex"] == "0304" * 8

        # revoke: terminal
        assert revoke_binding(token, photo_pub, conn) is True
        assert revoke_binding(token, photo_pub, conn) is False
        history = lookup_binding(token, conn)
        assert history[0]["binding_state"] == "candidate_revoked"
        assert history[0]["revoked_at"] is not None

        # a revoked binding can NEVER be re-recorded
        with pytest.raises(BindingError) as ei:
            record_binding(
                device_token=token, photo_key_pub_b64=photo_pub,
                attested_key_hash=attested_hash,
                server_challenge_hex="0506" * 8,
                bound_at="2026-11-29T13:00:00+00:00", conn=conn)
        assert ei.value.reason == "binding_revoked"

    def test_binding_a_new_photo_key_after_rotation(self,
                                                    conn_db, keys):
        """Rotation story: a NEW photo key binds fresh; the old
        binding stays in history as its own row."""
        conn = conn_db
        token = "tok-rot"
        old_pub = _pub_b64(keys["photo"])
        new_key = ec.generate_private_key(ec.SECP256R1())
        new_pub = _pub_b64(new_key)
        attested_hash = _key_hash(keys["attested"])

        record_binding(token, old_pub, attested_hash, "01" * 16,
                       "2026-11-29T12:00:00+00:00", conn)
        record_binding(token, new_pub, attested_hash, "02" * 16,
                       "2026-11-29T12:31:00+00:00", conn)
        history = lookup_binding(token, conn)
        assert len(history) == 2
        assert {h["photo_key_pub_b64"] for h in history} == \
            {old_pub, new_pub}
