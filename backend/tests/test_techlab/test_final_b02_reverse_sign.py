"""TM-06 FINAL B02 (reverse direction): OpenSSL-BINARY signs ->
Python verifies, completing the cross-language matrix:

  arm 1 (existing): Python signs -> OpenSSL binary verifies
                    -> Swift rebuilds bytes byte-exactly
  arm 2 (this suite): OpenSSL binary signs -> Python verifies
                    -> Swift byte-contract still holds (the
                      canonical bytes are identical regardless
                      of which side produced the signature)

The OpenSSL signing path uses `openssl dgst -sha256 -sign` with
the SAME key material, proving the canonical bytes are
provider-portable in BOTH directions.
"""

from __future__ import annotations

import base64
import subprocess
import sys
import tempfile
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from cryptography.hazmat.primitives import hashes, serialization  # noqa: E402
from cryptography.hazmat.primitives.asymmetric import ec  # noqa: E402

from techlab.evidence_v2 import (  # noqa: E402
    CandidateV2Context,
    sign_v2,
    verify_v2,
)
from techlab.evidence_v2.signing import (  # noqa: E402
    _openssl_binary,
)
from tests.test_techlab.test_tm06_evidence_v2_candidate import (  # noqa
    present_ctx,
)


def openssl_binary_sign(payload: bytes,
                        key_pem: bytes) -> bytes:
    """`openssl dgst -sha256 -sign key.pem` -> DER signature."""
    with tempfile.TemporaryDirectory() as td:
        td_path = Path(td)
        payload_f = td_path / "payload.bin"
        key_f = td_path / "key.pem"
        sig_f = td_path / "sig.bin"
        payload_f.write_bytes(payload)
        key_f.write_bytes(key_pem)
        r = subprocess.run(
            [_openssl_binary(), "dgst", "-sha256",
             "-sign", str(key_f),
             "-out", str(sig_f), str(payload_f)],
            capture_output=True, text=True, timeout=30)
        assert r.returncode == 0, r.stderr
        return sig_f.read_bytes()


class TestOpenSSLSignsPythonVerifies:
    def test_openssl_binary_signature_verifies_in_python(self):
        key = ec.generate_private_key(ec.SECP256R1())
        key_pem = key.private_bytes(
            encoding=serialization.Encoding.PEM,
            format=serialization.PrivateFormat.PKCS8,
            encryption_algorithm=serialization.NoEncryption())
        ctx = present_ctx()
        from techlab.evidence_v2.candidate import canonical_payload_v2
        payload = canonical_payload_v2(ctx)

        der = openssl_binary_sign(payload, key_pem)
        # Python (cryptography/OpenSSL lib) verifies the
        # binary-produced signature over the same bytes
        assert verify_v2(ctx, der, key.public_key())

    def test_bytes_identical_regardless_of_signing_side(self):
        # the canonical bytes are a PURE function of the context:
        # signing with arm 1 vs arm 2 must consume IDENTICAL bytes
        key = ec.generate_private_key(ec.SECP256R1())
        ctx = present_ctx()
        from techlab.evidence_v2.candidate import canonical_payload_v2
        payload = canonical_payload_v2(ctx)
        signed_by_python = sign_v2(ctx, key)
        assert base64.b64decode(
            signed_by_python["payload_b64"]) == payload

        key_pem = key.private_bytes(
            encoding=serialization.Encoding.PEM,
            format=serialization.PrivateFormat.PKCS8,
            encryption_algorithm=serialization.NoEncryption())
        der_from_binary = openssl_binary_sign(payload, key_pem)
        # and BOTH signatures verify over the SAME payload
        assert verify_v2(ctx, der_from_binary, key.public_key())
        assert verify_v2(
            ctx, base64.b64decode(
                signed_by_python["signature_der_b64"]),
            key.public_key())

    def test_tampered_payload_fails_the_binary_signature(self):
        import dataclasses
        key = ec.generate_private_key(ec.SECP256R1())
        ctx = present_ctx()
        from techlab.evidence_v2.candidate import canonical_payload_v2
        payload = canonical_payload_v2(ctx)
        key_pem = key.private_bytes(
            encoding=serialization.Encoding.PEM,
            format=serialization.PrivateFormat.PKCS8,
            encryption_algorithm=serialization.NoEncryption())
        der = openssl_binary_sign(payload, key_pem)

        evil = dataclasses.replace(ctx, latitude=0.0)
        evil_payload = canonical_payload_v2(evil)
        assert not verify_v2(evil_ctx_adapter(evil), der,
                             key.public_key())

    def test_cross_verification_matrix_complete(self):
        """The full matrix in one test:
        Python-sign -> Python-verify, Python-sign -> binary-verify,
        binary-sign -> Python-verify. (binary-sign -> binary-verify
        is openssl's own round trip - not ours to prove.)"""
        key = ec.generate_private_key(ec.SECP256R1())
        ctx = present_ctx()
        py_signed = sign_v2(ctx, key)
        py_der = base64.b64decode(py_signed["signature_der_b64"])
        payload = base64.b64decode(py_signed["payload_b64"])

        from techlab.evidence_v2.signing import openssl_binary_verify
        key_pub_pem = key.public_key().public_bytes(
            encoding=serialization.Encoding.PEM,
            format=serialization.PublicFormat.SubjectPublicKeyInfo)
        ok1, _ = openssl_binary_verify(payload, py_der, key_pub_pem)

        key_priv_pem = key.private_bytes(
            encoding=serialization.Encoding.PEM,
            format=serialization.PrivateFormat.PKCS8,
            encryption_algorithm=serialization.NoEncryption())
        bin_der = openssl_binary_sign(payload, key_priv_pem)
        ok2 = verify_v2(ctx, bin_der, key.public_key())

        ok3 = verify_v2(ctx, py_der, key.public_key())
        assert ok1 and ok2 and ok3, (ok1, ok2, ok3)


def evil_ctx_adapter(ctx: CandidateV2Context) -> CandidateV2Context:
    """verify_v2 takes a context and rebuilds the canonical bytes
    itself - pass through (the evil context IS the input)."""
    return ctx
