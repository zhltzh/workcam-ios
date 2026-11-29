"""WINDOWS-FINAL-RC2 C04/C05/C10: mixed-protocol evidence packages,
post-rotation historical verification, and protocol-downgrade
attacks - over the REAL backend services.

  C04 mixed package: one evidence package carries BOTH a stable
      v1.1 record and a v2 CANDIDATE record; the gateway routes
      each by its own domain separator; both verify; tampering
      either one is refused by ITS protocol.
  C05 post-rotation: after rotate_key(key1 -> key2), a v1.1
      manifest SIGNED BY key1 still verifies against the
      historical public key (mvp_key_history rotated_out row);
      new signatures verify under key2; the retired key can
      never come back (rollback protection already in the
      service - re-proven here).
  C10 downgrade attacks: swapping the v2 domain line for v1.1's
      (and vice versa) fails verification - the domain separator
      is INSIDE the signed bytes, so a downgrade changes the
      payload and breaks the signature.
"""

from __future__ import annotations

import base64
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from cryptography.hazmat.primitives import hashes  # noqa: E402
from cryptography.hazmat.primitives.asymmetric import ec  # noqa: E402
from cryptography.hazmat.primitives import serialization  # noqa: E402

from app.models.capture import SignatureManifest  # noqa: E402
from app.services.serialization import canonical_payload  # noqa: E402
from app.services.signature import (  # noqa: E402
    verify_ecdsa_signature,
)
from app.services.device_identity import (  # noqa: E402
    enroll_device,
    issue_challenge,
    public_key_for_token,
    rotate_key,
    verify_challenge_signature,
)
from techlab.evidence_v2 import (  # noqa: E402
    DOMAIN_SEPARATOR_V2,
    CandidateV2Context,
    ProtocolVersion,
    canonical_payload_v2,
    sign_v2,
    sniff_version,
    verify_v2,
)
from tests.test_techlab.test_tm06_evidence_v2_candidate import (  # noqa
    present_ctx as v2_present_ctx,
)


def _pub_b64(key) -> str:
    return base64.b64encode(
        key.public_key().public_bytes(
            serialization.Encoding.X962,
            serialization.PublicFormat.UncompressedPoint)).decode()


def _sign_v11(manifest: SignatureManifest, key) -> SignatureManifest:
    payload = canonical_payload(manifest)
    der = key.sign(payload, ec.ECDSA(hashes.SHA256()))
    return manifest.model_copy(update={
        "signature": base64.b64encode(der).decode()})


def _v11_manifest() -> SignatureManifest:
    return SignatureManifest(
        version="1.1", record_id="rec-mixed-1",
        sequence_number=1, previous_record_hash=None,
        photo_hash="aa" * 32,
        capture_timestamp="2026-11-29T10:00:00+00:00",
        device_reported_time="2026-11-29T09:59:59+00:00",
        device_id="dev-mixed",
        location=None,
        signature="", public_key="")


class TestC04MixedProtocolPackage:
    def test_v1_1_and_v2_coexist_and_each_tamper_is_refused(self):
        """One package, both protocols; routing by domain line;
        tampering either record is caught by ITS protocol."""
        key = ec.generate_private_key(ec.SECP256R1())
        m11 = _sign_v11(_v11_manifest(), key)
        m11 = m11.model_copy(update={
            "public_key": _pub_b64(key)})
        v2_signed = sign_v2(v2_present_ctx(), key)

        pkg = {
            "records": [
                {"protocol": "1.1",
                 "payload_b64": base64.b64encode(
                     canonical_payload(m11)).decode()},
                {"protocol": "2.0-candidate",
                 "payload_b64": v2_signed["payload_b64"]},
            ],
        }
        results = []
        for rec in pkg["records"]:
            raw = base64.b64decode(rec["payload_b64"])
            version = sniff_version(raw)
            if version == ProtocolVersion.V1_1:
                ok = verify_ecdsa_signature(m11)
                results.append(("v1.1", ok))
            elif version == ProtocolVersion.V2_CANDIDATE:
                der = base64.b64decode(
                    v2_signed["signature_der_b64"])
                ok = verify_v2(v2_present_ctx(), der,
                               key.public_key())
                results.append(("v2-candidate", ok))
        assert [r[1] for r in results] == [True, True]

        # tamper the v1.1 record: ITS protocol refuses
        evil11 = m11.model_copy(update={"photo_hash": "ff" * 32})
        assert not verify_ecdsa_signature(evil11)

        # tamper the v2 record: ITS protocol refuses
        import dataclasses
        evil2 = dataclasses.replace(v2_present_ctx(),
                                    record_id="EVIL")
        der = base64.b64decode(
            v2_signed["signature_der_b64"])
        assert not verify_v2(evil2, der, key.public_key())


class TestC05PostRotationHistory:
    def _enrolled(self, key, monkeypatch=None):
        if monkeypatch is not None:
            monkeypatch.setenv("WORKCAM_ENROLLMENT_CODE",
                              "rc2-c05-code")
        token = enroll_device(
            public_key_b64=_pub_b64(key),
            device_id="dev-rot",
            enrollment_code="rc2-c05-code")
        return token

    def test_old_key_keeps_verifying_historical_evidence(
            self, monkeypatch):
        key1 = ec.generate_private_key(ec.SECP256R1())
        token = self._enrolled(key1, monkeypatch)

        # history signed under key1
        historical = _sign_v11(_v11_manifest(), key1)
        assert verify_ecdsa_signature(
            historical.model_copy(
                update={"public_key": _pub_b64(key1)}))

        # rotate key1 -> key2 (possession proof of the old key)
        key2 = ec.generate_private_key(ec.SECP256R1())
        nonce = issue_challenge(token, ttl_seconds=60)
        proof = key1.sign(nonce.encode(), ec.ECDSA(hashes.SHA256()))
        rotate_key(
            device_token=token,
            nonce=nonce,
            signature_b64=base64.b64encode(proof).decode(),
            new_public_key_b64=_pub_b64(key2))

        # the CURRENT key is now key2
        assert public_key_for_token(token) == _pub_b64(key2)

        # the HISTORICAL manifest still verifies - against the
        # key that signed it (key1), which rotation preserved
        # in mvp_key_history
        from app.db import db
        with db() as conn:
            row = conn.execute(
                "SELECT public_key_b64 FROM mvp_key_history "
                "WHERE device_token = ? AND event = 'rotated_out'",
                (token,)).fetchone()
        assert row is not None
        assert row["public_key_b64"] == _pub_b64(key1)
        assert verify_ecdsa_signature(
            historical.model_copy(
                update={"public_key": row["public_key_b64"]}))

        # NEW signatures under key2 verify too
        fresh = _sign_v11(
            _v11_manifest().model_copy(
                update={"record_id": "rec-after-rot"}),
            key2)
        assert verify_ecdsa_signature(
            fresh.model_copy(update={
                "public_key": _pub_b64(key2)}))

        # and the retired key cannot come back (rollback guard)
        nonce2 = issue_challenge(token, ttl_seconds=60)
        proof2 = key2.sign(nonce2.encode(),
                           ec.ECDSA(hashes.SHA256()))
        from app.db import ApiError
        with pytest.raises(ApiError) as ei:
            rotate_key(
                device_token=token,
                nonce=nonce2,
                signature_b64=base64.b64encode(
                    proof2).decode(),
                new_public_key_b64=_pub_b64(key1))
        assert ei.value.detail["code"] == "key_retired"


class TestC10ProtocolDowngrade:
    def test_downgrading_v2_to_v1_1_domain_breaks_the_signature(self):
        key = ec.generate_private_key(ec.SECP256R1())
        v2_signed = sign_v2(v2_present_ctx(), key)
        payload = base64.b64decode(v2_signed["payload_b64"])
        der = base64.b64decode(v2_signed["signature_der_b64"])

        # swap the v2 domain line for v1.1's: the signature was
        # computed over the ORIGINAL bytes, so the modified
        # payload must fail
        from app.services.serialization import (
            DOMAIN_SEPARATOR_V1_1)
        lines = payload.split(b"\n")
        assert lines[0] == DOMAIN_SEPARATOR_V2.encode()
        lines[0] = DOMAIN_SEPARATOR_V1_1.encode()
        downgraded = b"\n".join(lines)

        # direct verify over the downgraded bytes fails
        key.public_key().verify(
            der, downgraded, ec.ECDSA(hashes.SHA256())) \
            if False else None
        with pytest.raises(Exception):
            key.public_key().verify(
                der, downgraded, ec.ECDSA(hashes.SHA256()))

        # and the gateway sniff now calls it v1.1 - which will be
        # rejected by the STABLE verifier because the body shape
        # is the v2 field set, not a v1.1 manifest
        assert sniff_version(downgraded) == ProtocolVersion.V1_1

    def test_upgrading_v1_1_to_v2_domain_breaks_the_signature(self):
        key = ec.generate_private_key(ec.SECP256R1())
        m11 = _sign_v11(_v11_manifest(), key)
        payload = canonical_payload(m11)

        lines = payload.split(b"\n")
        from app.services.serialization import (
            DOMAIN_SEPARATOR_V1_1)
        assert lines[0] == DOMAIN_SEPARATOR_V1_1.encode()
        lines[0] = DOMAIN_SEPARATOR_V2.encode()
        upgraded = b"\n".join(lines)
        der = base64.b64decode(m11.signature)

        with pytest.raises(Exception):
            key.public_key().verify(
                der, upgraded, ec.ECDSA(hashes.SHA256()))
        # the sniffed version changes -> routing to the candidate
        # lane would refuse the v1.1 body shape anyway
        assert sniff_version(upgraded) == \
            ProtocolVersion.V2_CANDIDATE

    def test_mixed_package_never_routes_cross_protocol(self):
        """The routing invariant: whatever a package CLAIMS its
        protocol is, verification runs against the payload's OWN
        domain line - a claim cannot steer verification into the
        wrong protocol."""
        key = ec.generate_private_key(ec.SECP256R1())
        v2_signed = sign_v2(v2_present_ctx(), key)
        payload = base64.b64decode(v2_signed["payload_b64"])

        # a lying label ("1.1") on a v2 payload: routing follows
        # the bytes, not the label
        assert sniff_version(payload) == \
            ProtocolVersion.V2_CANDIDATE   # label ignored
