"""TM-06 IS01/IS02: REAL cross-language v2 signature tests.

Round trips executed for real:
  1. Python (cryptography/OpenSSL-lib) signs the v2 canonical bytes
  2. the OpenSSL BINARY (`openssl dgst -verify`) verifies the same
     signature - an independent usage path of the provider family
  3. tampering ANY covered field breaks verification (proven over
     the real signature, extending the A-queue byte-level proofs)
  4. the vectors for the Swift suite are written to disk: Swift
     reproduces the canonical bytes byte-exactly and validates the
     signature over them (see CaptureSignatureVectorTests).
"""

from __future__ import annotations

import base64
import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from cryptography.hazmat.primitives import hashes  # noqa: E402
from cryptography.hazmat.primitives.asymmetric import ec  # noqa: E402

from techlab.evidence_v2 import (  # noqa: E402
    CandidateV2Context,
    sign_v2,
    verify_v2,
)
from techlab.evidence_v2.signing import (  # noqa: E402
    VECTORS_OUT,
    build_cross_language_vectors,
    openssl_binary_verify,
    pubkey_pem,
)
from tests.test_techlab.test_tm06_evidence_v2_candidate import (  # noqa
    missing_ctx,
    present_ctx,
)


class TestRealSignVerify:
    def test_python_signs_and_verifies_over_canonical_bytes(self):
        key = ec.generate_private_key(ec.SECP256R1())
        signed = sign_v2(present_ctx(), key)
        der = base64.b64decode(signed["signature_der_b64"])
        assert verify_v2(present_ctx(), der, key.public_key())

    def test_openssl_binary_verifies_the_same_signature(self):
        key = ec.generate_private_key(ec.SECP256R1())
        signed = sign_v2(present_ctx(), key)
        ok, out = openssl_binary_verify(
            base64.b64decode(signed["payload_b64"]),
            base64.b64decode(signed["signature_der_b64"]),
            pubkey_pem(key))
        assert ok, f"openssl binary refused the signature: {out}"

    def test_tampering_a_covered_field_breaks_real_verification(
            self):
        import dataclasses
        key = ec.generate_private_key(ec.SECP256R1())
        signed = sign_v2(present_ctx(), key)
        der = base64.b64decode(signed["signature_der_b64"])
        # tamper the LATITUDE (a covered field): verification dies
        evil = dataclasses.replace(present_ctx(), latitude=0.0)
        assert not verify_v2(evil, der, key.public_key())
        # tamper the SESSION (burst isolation field)
        evil2 = dataclasses.replace(present_ctx(),
                                     capture_session_id="EVIL")
        assert not verify_v2(evil2, der, key.public_key())
        # tamper the MISSING-REASON grammar on the missing variant
        key2 = ec.generate_private_key(ec.SECP256R1())
        signed2 = sign_v2(missing_ctx(), key2)
        der2 = base64.b64decode(signed2["signature_der_b64"])
        evil3 = dataclasses.replace(missing_ctx(),
                                     missing_reason="EVIL")
        assert not verify_v2(evil3, der2, key2.public_key())

    def test_missing_location_variant_signs_and_verifies(self):
        key = ec.generate_private_key(ec.SECP256R1())
        signed = sign_v2(missing_ctx(), key)
        der = base64.b64decode(signed["signature_der_b64"])
        assert verify_v2(missing_ctx(), der, key.public_key())
        # the honest absence is INSIDE the signed bytes
        payload = base64.b64decode(signed["payload_b64"])
        assert b"missing_reason=no_fix_yet" in payload


class TestVectorEmission:
    def test_cross_language_vectors_written_for_the_swift_suite(
            self, tmp_path):
        vectors = build_cross_language_vectors()
        assert len(vectors) == 2
        for v in vectors:
            # every vector is self-contained: payload bytes,
            # sha256, DER signature, r/s, public key
            payload = base64.b64decode(v["payload_b64"])
            import hashlib
            assert hashlib.sha256(payload).hexdigest() == \
                v["payload_sha256"]
            # and the DER signature really verifies over the bytes
            key = ec.EllipticCurvePublicKey.from_encoded_point(
                ec.SECP256R1(),
                base64.b64decode(v["public_key_b64"]))
            key.verify(base64.b64decode(v["signature_der_b64"]),
                       payload, ec.ECDSA(hashes.SHA256()))
        out = tmp_path / "vectors.json"
        out.write_text(json.dumps(
            {"version": "cross-lang-sig-vectors/1.0",
             "protocol": "WorkCam-Sig-v2-CANDIDATE",
             "vectors": vectors}, indent=1) + "\n",
            encoding="utf-8")
        # refresh BOTH on-disk copies for Swift: the canonical
        # test-vectors file AND the Swift test bundle's resource
        # mirror (the comment always said "for Swift" but the
        # mirror was never written - every regeneration left the
        # two copies drifted; found by the G05 session's file
        # audit after an ENOSPC corruption scare)
        VECTORS_OUT.parent.mkdir(parents=True, exist_ok=True)
        VECTORS_OUT.write_text(out.read_text(encoding="utf-8"),
                                encoding="utf-8")
        swift_mirror = (VECTORS_OUT.parents[3]
                        / "swift" / "WorkCamCore" / "Tests"
                        / "WorkCamCoreTests" / "Resources"
                        / "cross-language-signature-vectors.json")
        if swift_mirror.exists():
            swift_mirror.write_text(
                out.read_text(encoding="utf-8"), encoding="utf-8")


class TestSignatureShape:
    def test_raw_rs_matches_der(self):
        from cryptography.hazmat.primitives.asymmetric.utils import (
            decode_dss_signature)
        key = ec.generate_private_key(ec.SECP256R1())
        signed = sign_v2(present_ctx(), key)
        der = base64.b64decode(signed["signature_der_b64"])
        r, s = decode_dss_signature(der)
        assert str(r) == signed["signature_r"]
        assert str(s) == signed["signature_s"]
