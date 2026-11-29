"""App Attest server-side VERIFICATION LOGIC (WINDOWS-FINAL-RC2 B01-B06/B09).

Implements the Apple-official verification steps so that the ONLY
remaining gap is real Apple material. Per the task sheet: logic is
developed and proven with SYNTHETIC material (test chains, test
assertions); the capability stays DEVICE_PENDING until a real
device pass, and APPLE_ATTESTED is never enabled by this code.

Apple protocol references (the structure this module implements):
  - Attestation object: a CBOR map { "fmt": "apple-appattest",
    "attStmt": { "x5c": [leaf, intermediates...], "nonce": bytes } }.
  - Nonce rule: SHA-256(challenge || key_hash) - the SAME formula
    already live in app_attest.derive_attestation_nonce (the one
    place our convention IS Apple's rule; byte-tested).
  - Cert chain: leaf -> intermediates -> Apple App Attest Root CA.
    The TRUST ROOT IS CONFIGURATION, never hardcoded: production
    installs the real Apple root; tests inject a synthetic root.
  - Leaf extensions (Apple OIDs):
      1.2.840.113635.100.8.2  = attested nonce (must equal the
                                recomputed nonce)
      1.2.840.113635.100.8.3  = app_id ("team_id.bundle_id")
  - Assertion: message = authenticatorData || SHA256(clientData);
    authenticatorData = keyId(32) || counter(4, big-endian);
    signature is ECDSA-SHA256 under the attested key.

HONESTY (invariants enforced by tests):
  - No function here returns an "apple_attested" anything; the
    strongest verdict is VerificationOutcome with the named
    per-step results, exactly as the live endpoints report.
  - Every refusal is named; nothing silently degrades.
"""

from __future__ import annotations

import base64
import hashlib
import struct
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Optional

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, padding


class VerificationError(Exception):
    """Named refusal - one per protocol step."""

    def __init__(self, step: str, reason: str, detail: str = ""):
        super().__init__(f"{step}.{reason}"
                         + (f": {detail}" if detail else ""))
        self.step = step
        self.reason = reason
        self.detail = detail


# ============================================================ CBOR (minimal)

class _CBORError(Exception):
    """Malformed CBOR per the restricted profile below."""


class _Cursor:
    __slots__ = ("data", "pos")

    def __init__(self, data: bytes):
        self.data = data
        self.pos = 0

    def take(self, n: int) -> bytes:
        if self.pos + n > len(self.data):
            raise _CBORError("truncated")
        chunk = self.data[self.pos:self.pos + n]
        self.pos += n
        return chunk

    def head(self) -> int:
        return self.take(1)[0]

    def argument(self, info: int) -> int:
        if info < 24:
            return info
        n = {24: 1, 25: 2, 26: 4, 27: 8}.get(info)
        if n is None:
            raise _CBORError(f"unsupported info {info}")
        return int.from_bytes(self.take(n), "big")


def _decode(cur: _Cursor) -> object:
    first = cur.head()
    major, info = first >> 5, first & 0x1F
    arg = cur.argument(info)
    if major == 0:
        return arg
    if major == 1:
        return -1 - arg
    if major == 2:
        return bytes(cur.take(arg))
    if major == 3:
        try:
            return cur.take(arg).decode("utf-8")
        except UnicodeDecodeError as e:
            raise _CBORError("bad utf-8") from e
    if major == 4:
        return [_decode(cur) for _ in range(arg)]
    if major == 5:
        out: dict = {}
        for _ in range(arg):
            key = _decode(cur)
            if not isinstance(key, str):
                raise _CBORError(f"non-text map key: {key!r}")
            if key in out:
                raise _CBORError(f"duplicate key: {key!r}")
            out[key] = _decode(cur)
        return out
    if major == 7:
        if info == 20:
            return False
        if info == 21:
            return True
        if info == 22:
            return None
        raise _CBORError(f"unsupported simple {info}")
    raise _CBORError(f"unsupported major {major}")


def cbor_decode(data: bytes) -> object:
    """Decode ONE CBOR item (major types 0-5 + the simple values
    Apple's attestation format uses) and require the buffer fully
    consumed - no trailing-garbage tolerance."""
    cur = _Cursor(data)
    value = _decode(cur)
    if cur.pos != len(data):
        raise _CBORError(f"trailing bytes: {len(data) - cur.pos}")
    return value


# ================================================== Apple OID constants

OID_APPLE_NONCE = x509.ObjectIdentifier("1.2.840.113635.100.8.2")
OID_APPLE_APP_ID = x509.ObjectIdentifier("1.2.840.113635.100.8.3")


# ============================================ attestation object (B03)

@dataclass(frozen=True)
class AttestationObject:
    """Strictly-validated Apple attestation object."""
    fmt: str
    x5c: list                       # [bytes] DER certs, leaf first
    nonce: bytes


def parse_attestation(raw: bytes) -> AttestationObject:
    """Strict field validation per the Apple format. Named
    refusals for every malformed shape."""
    try:
        obj = cbor_decode(raw)
    except _CBORError as e:
        raise VerificationError("attestation", "bad_cbor", str(e))
    if not isinstance(obj, dict):
        raise VerificationError("attestation", "not_a_map")
    for key in ("fmt", "attStmt"):
        if key not in obj:
            raise VerificationError("attestation", f"missing_{key}")
    if obj["fmt"] != "apple-appattest":
        raise VerificationError("attestation", "bad_fmt",
                                 str(obj["fmt"]))
    stmt = obj["attStmt"]
    if not isinstance(stmt, dict):
        raise VerificationError("attestation", "attStmt_not_a_map")
    for key in ("x5c", "nonce"):
        if key not in stmt:
            raise VerificationError("attestation",
                                    f"missing_{key}")
    x5c = stmt["x5c"]
    if not isinstance(x5c, list) or not x5c:
        raise VerificationError("attestation", "x5c_not_a_list")
    for entry in x5c:
        if not isinstance(entry, (bytes, bytearray)):
            raise VerificationError("attestation",
                                    "x5c_entry_not_bytes")
    nonce = stmt["nonce"]
    if not isinstance(nonce, (bytes, bytearray)) \
            or len(nonce) != 32:
        raise VerificationError("attestation", "bad_nonce",
                                 f"len={len(nonce)}")
    return AttestationObject(fmt=obj["fmt"],
                             x5c=[bytes(e) for e in x5c],
                             nonce=bytes(nonce))


# ============================================ cert-chain verification (B01/B02)

@dataclass
class TrustConfig:
    """The ONLY place a trust root enters. Production installs
    the real Apple App Attest Root CA here; tests inject a
    synthetic root. NEVER commit a root here."""
    root_pem: bytes
    expected_app_id: Optional[str] = None     # "team.bundle"
    now: Optional[datetime] = None            # injected clock
    min_chain_len: int = 2                    # leaf + >=1 issuer


def _load_cert(der: bytes) -> x509.Certificate:
    return x509.load_der_x509_certificate(der)


def _verify_issued(child: x509.Certificate,
                   issuer: x509.Certificate) -> None:
    """Signature + subject/issuer name binding (covers EC and RSA
    issuer keys via verify_directly_issued_by)."""
    if child.issuer != issuer.subject:
        raise VerificationError("cert_chain", "name_mismatch",
                                f"{child.issuer.rfc4514_string()}"
                                f" != "
                                f"{issuer.subject.rfc4514_string()}")
    try:
        child.verify_directly_issued_by(issuer)
    except Exception as e:
        raise VerificationError("cert_chain", "signature_bad",
                                str(e))


def _ext_bytes(cert: x509.Certificate, oid) -> Optional[bytes]:
    try:
        ext = cert.extensions.get_extension_for_oid(oid)
    except x509.ExtensionNotFound:
        return None
    value = ext.value
    return getattr(value, "value", None) \
        if hasattr(value, "value") else None


@dataclass(frozen=True)
class ChainOutcome:
    leaf: x509.Certificate
    leaf_nonce: Optional[bytes]
    leaf_app_id: Optional[str]


def verify_chain(att: AttestationObject,
                 trust: TrustConfig) -> ChainOutcome:
    """Chain validation: leaf -> ... -> the configured root, with
    validity-period + Apple-extension extraction on the leaf.
    Named refusals per step."""
    certs = [_load_cert(d) for d in att.x5c]
    if len(certs) < trust.min_chain_len:
        raise VerificationError("cert_chain", "chain_too_short",
                                f"{len(certs)} < "
                                f"{trust.min_chain_len}")
    if trust.root_pem.startswith(b"-----"):
        root = x509.load_pem_x509_certificate(trust.root_pem)
    else:
        root = x509.load_der_x509_certificate(trust.root_pem)

    now = trust.now or datetime.now(timezone.utc)
    for i, cert in enumerate(certs):
        na = cert.not_valid_before_utc
        nb = cert.not_valid_after_utc
        if not (na <= now <= nb):
            raise VerificationError(
                "cert_chain", "validity_window",
                f"cert[{i}] not valid at {now.isoformat()}")

    # walk leaf -> configured root
    for child, issuer in zip(certs, certs[1:]):
        _verify_issued(child, issuer)
    _verify_issued(certs[-1], root)

    leaf = certs[0]
    leaf_nonce = _ext_bytes(leaf, OID_APPLE_NONCE)
    leaf_app_id_bytes = _ext_bytes(leaf, OID_APPLE_APP_ID)
    leaf_app_id = None
    if leaf_app_id_bytes is not None:
        try:
            leaf_app_id = leaf_app_id_bytes.decode("utf-8")
        except UnicodeDecodeError:
            raise VerificationError(
                "cert_chain", "app_id_not_utf8")
    return ChainOutcome(leaf=leaf, leaf_nonce=leaf_nonce,
                        leaf_app_id=leaf_app_id)


# ============================================ nonce + app-id binding (B04/B05)

def verify_nonce(outcome: ChainOutcome,
                 attestation_nonce: bytes,
                 expected_nonce: bytes) -> None:
    """Both nonce carriers must match the recomputed
    SHA-256(challenge || key_hash)."""
    if attestation_nonce != expected_nonce:
        raise VerificationError("nonce", "object_mismatch",
                                "attStmt.nonce != recomputed")
    if outcome.leaf_nonce is None:
        raise VerificationError("nonce", "leaf_extension_missing")
    if outcome.leaf_nonce != expected_nonce:
        raise VerificationError("nonce", "leaf_extension_mismatch")


def verify_app_id(outcome: ChainOutcome,
                  trust: TrustConfig) -> None:
    """The leaf's app_id (team.bundle) must equal the expected."""
    if trust.expected_app_id is None:
        raise VerificationError("app_id", "expected_not_configured")
    if outcome.leaf_app_id is None:
        raise VerificationError("app_id", "leaf_extension_missing")
    if outcome.leaf_app_id != trust.expected_app_id:
        raise VerificationError("app_id", "mismatch",
                                f"{outcome.leaf_app_id} != "
                                f"{trust.expected_app_id}")
    if "." not in outcome.leaf_app_id:
        raise VerificationError("app_id", "not_team_bundle_form")


def verify_key_id(outcome: ChainOutcome,
                  key_hash: bytes) -> None:
    """The attested public key's SHA-256 (over the compressed EC
    point) must equal the requesting key hash - the binding the
    live /complete endpoint checks at the id level; here it is
    checked against the CHAIN's leaf public key."""
    pub = outcome.leaf.public_key()
    if not isinstance(pub, ec.EllipticCurvePublicKey):
        raise VerificationError("key_id", "not_ec_public_key")
    point = pub.public_bytes(
        serialization.Encoding.X962,
        serialization.PublicFormat.CompressedPoint)
    digest = hashlib.sha256(point).hexdigest()
    if digest != key_hash.hex():
        raise VerificationError("key_id", "mismatch",
                                f"{digest} != {key_hash.hex()}")


# ============================================ assertion verification (B05/B06)

@dataclass(frozen=True)
class AssertionObject:
    key_id: bytes                   # 32 bytes
    counter: int                     # uint32 big-endian


def parse_authenticator_data(auth_data: bytes) -> AssertionObject:
    """Apple assertion authenticator data: keyId(32) ||
    counter(4, big-endian). Named refusals on shape."""
    if len(auth_data) < 36:
        raise VerificationError("assertion", "auth_data_too_short",
                                f"{len(auth_data)} < 36")
    key_id = auth_data[:32]
    counter = struct.unpack(">I", auth_data[32:36])[0]
    return AssertionObject(key_id=key_id, counter=counter)


def verify_assertion_signature(auth_data: bytes,
                               client_data: bytes,
                               signature: bytes,
                               attested_key: ec.EllipticCurvePublicKey
                               ) -> None:
    """Apple rule: message = authenticatorData ||
    SHA256(clientData); ECDSA-SHA256 under the attested key."""
    message = auth_data + hashlib.sha256(client_data).digest()
    try:
        attested_key.verify(signature, message,
                            ec.ECDSA(hashes.SHA256()))
    except Exception as e:
        raise VerificationError("assertion", "signature_invalid",
                                str(e))


# ============================================ hostile-input matrix (B09)

def verify_attestation_full(raw_attestation: bytes,
                            challenge: bytes,
                            key_hash: bytes,
                            trust: TrustConfig) -> dict:
    """The B10 endpoint surface: every step named, every refusal
    typed, the result is NEVER an 'attested' boolean - it is the
    step-by-step record the honest vocabulary requires."""
    expected = hashlib.sha256(challenge + key_hash).digest()
    att = parse_attestation(raw_attestation)
    outcome = verify_chain(att, trust)
    verify_nonce(outcome, att.nonce, expected)
    verify_app_id(outcome, trust)
    verify_key_id(outcome, key_hash)
    # RC2-S01 double-key fix: surface the ATTESTED key's public
    # key (from the leaf certificate) so /assertion can verify
    # under the RIGHT key - the enrolled photo-signing key is a
    # DIFFERENT key on real devices and must never be used here.
    pub = outcome.leaf.public_key()
    attested_pub_b64 = base64 \
        .b64encode(pub.public_bytes(
            serialization.Encoding.X962,
            serialization.PublicFormat.UncompressedPoint)) \
        .decode("ascii")
    return {
        "verdict": "server_verification_logic_passed",
        "steps": ["attestation_parsed", "cert_chain",
                  "nonce_object", "nonce_leaf",
                  "app_id", "key_id"],
        "attested_key_pub_b64": attested_pub_b64,
        "note": "SYNTHETIC-PROOFED LOGIC ONLY - real Apple "
                "material required before any product claim; "
                "the state remains DEVICE_PENDING / NOT_ATTESTED",
    }
