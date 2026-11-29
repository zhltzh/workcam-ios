"""TM-06 IS01/IS02: the v2 CANDIDATE signing wrapper + REAL
cross-language signature tests.

IS01 - the remaining protocol piece: ECDSA-P256(SHA-256) over the
       v2 canonical bytes, with the SAME grammar as the stable
       signature service (verify_signature_with_details), clearly
       labeled CANDIDATE.
IS02 - real cross-language round trip:
         1. Python signs (cryptography == OpenSSL library path)
         2. the OpenSSL BINARY verifies the same signature via
            `openssl dgst -verify` (a second, independent usage
            path of the same provider family)
         3. the signature vector (canonical bytes + sig + pubkey)
            is written for the Swift suite: Swift reproduces the
            canonical bytes byte-exactly (SHA-256 match proves the
            serialization contract), and the Swift-side verifier
            validates the signature over those bytes.
"""

from __future__ import annotations

import base64
import hashlib
import subprocess
import sys
from pathlib import Path

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import (
    decode_dss_signature,
)

from techlab.evidence_v2 import (
    CandidateV2Context,
    CandidateV2Error,
    canonical_payload_v2,
)

REPO = Path(__file__).resolve().parents[3]
VECTORS_OUT = (REPO / "test-vectors" / "signature-v2"
               / "cross-language-signature-vectors.json")


class CandidateSigningError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


def sign_v2(ctx: CandidateV2Context,
             key: ec.EllipticCurvePrivateKey) -> dict:
    """Sign the v2 canonical bytes. Returns DER + raw (r,s) +
    pubkey material. The signature covers EXACTLY the canonical
    payload - nothing else enters the math."""
    payload = canonical_payload_v2(ctx)
    der = key.sign(payload, ec.ECDSA(hashes.SHA256()))
    r, s = decode_dss_signature(der)
    pub_b64 = base64.b64encode(
        key.public_key().public_bytes(
            encoding=serialization.Encoding.X962,
            format=serialization.PublicFormat.UncompressedPoint)
    ).decode()
    return {
        "payload_b64": base64.b64encode(payload).decode(),
        "payload_sha256": hashlib.sha256(payload).hexdigest(),
        "signature_der_b64": base64.b64encode(der).decode(),
        "signature_r": str(r),
        "signature_s": str(s),
        "public_key_b64": pub_b64,
        "algorithm": "ECDSA-P256-SHA256",
        "protocol": "WorkCam-Sig-v2-CANDIDATE",
    }


def verify_v2(ctx: CandidateV2Context,
              signature_der: bytes,
              public_key: ec.EllipticCurvePublicKey) -> bool:
    """The candidate verification: canonical bytes + signature +
    key. Historical note: v1/v1.1 verify through the STABLE service
    (signature.py) - this function is the CANDIDATE lane only."""
    payload = canonical_payload_v2(ctx)
    try:
        public_key.verify(signature_der, payload,
                          ec.ECDSA(hashes.SHA256()))
        return True
    except Exception:
        return False


def _openssl_binary() -> str:
    """Locate the OpenSSL BINARY (the PATH has none on this host;
    Git for Windows ships one). Falls back to bare 'openssl'."""
    candidates = [
        r"C:\Program Files\Git\usr\bin\openssl.exe",
        r"C:\Program Files\Git\mingw64\bin\openssl.exe",
        "openssl",
    ]
    for c in candidates:
        if Path(c).exists() or c == "openssl":
            return c
    return "openssl"


def openssl_binary_verify(payload: bytes, signature_der: bytes,
                          public_key_pem: bytes) -> tuple[bool, str]:
    """The independent OpenSSL BINARY check: `openssl dgst
    -sha256 -verify pubkey -signature sig file`. A second usage
    path proving the signature is provider-portable, not a
    cryptography-module artifact."""
    import tempfile
    with tempfile.TemporaryDirectory() as td:
        td_path = Path(td)
        payload_f = td_path / "payload.bin"
        sig_f = td_path / "sig.bin"
        pub_f = td_path / "pub.pem"
        payload_f.write_bytes(payload)
        sig_f.write_bytes(signature_der)
        pub_f.write_bytes(public_key_pem)
        r = subprocess.run(
            [_openssl_binary(), "dgst", "-sha256",
             "-verify", str(pub_f),
             "-signature", str(sig_f), str(payload_f)],
            capture_output=True, text=True, timeout=30)
        return (r.returncode == 0
                and "Verified OK" in r.stdout), r.stdout.strip()


def pubkey_pem(key: ec.EllipticCurvePrivateKey) -> bytes:
    return key.public_key().public_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PublicFormat.SubjectPublicKeyInfo)


def build_cross_language_vectors() -> list[dict]:
    """Sign a representative v2 context set with fresh keys; each
    vector carries everything Swift needs: the context fields,
    the expected canonical bytes, the signature, the public key."""
    from tests.test_techlab.test_tm06_evidence_v2_candidate import (
        missing_ctx as _unused,       # noqa: F401  (import parity)
        present_ctx,
    )
    vectors = []
    cases = [
        ("present_location", present_ctx()),
        ("missing_location", None),   # built below
    ]
    for name, ctx in cases:
        if ctx is None:
            from tests.test_techlab.test_tm06_evidence_v2_candidate \
                import missing_ctx
            ctx = missing_ctx()
        key = ec.generate_private_key(ec.SECP256R1())
        signed = sign_v2(ctx, key)
        vectors.append({
            "name": f"v2_{name}",
            "context": {
                "protocol": ctx.protocol,
                "record_id": ctx.record_id,
                "sequence_number": ctx.sequence_number,
                "previous_record_hash": ctx.previous_record_hash,
                "photo_hash": ctx.photo_hash,
                "capture_session_id": ctx.capture_session_id,
                "sample_time": ctx.sample_time,
                "sample_time_trust": ctx.sample_time_trust,
                "location_state": ctx.location_state,
                "latitude": ctx.latitude,
                "longitude": ctx.longitude,
                "accuracy_m": ctx.accuracy_m,
                "altitude_m": ctx.altitude_m,
                "location_source": ctx.location_source,
                "fix_time": ctx.fix_time,
                "missing_reason": ctx.missing_reason,
                "capture_timestamp": ctx.capture_timestamp,
                "device_reported_time": ctx.device_reported_time,
                "device_id": ctx.device_id,
            },
            **signed,
        })
    return vectors
