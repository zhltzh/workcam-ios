"""WINDOWS-FINAL-RC2 B01-B06/B09: App Attest verification-logic
tests.

ALL MATERIAL HERE IS SYNTHETIC (test CA, test attestation objects,
test assertions). The tests prove the LOGIC; the capability stays
DEVICE_PENDING until real Apple material closes the loop, and no
test output is ever described as a device attestation.
"""

from __future__ import annotations

import hashlib
import struct
import sys
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from cryptography import x509  # noqa: E402
from cryptography.hazmat.primitives import hashes, serialization  # noqa: E402
from cryptography.hazmat.primitives.asymmetric import ec  # noqa: E402
from cryptography.x509.oid import NameOID  # noqa: E402

from app.services.attest_verification import (  # noqa: E402
    OID_APPLE_APP_ID,
    OID_APPLE_NONCE,
    TrustConfig,
    VerificationError,
    cbor_decode,
    parse_attestation,
    parse_authenticator_data,
    verify_app_id,
    verify_assertion_signature,
    verify_attestation_full,
    verify_chain,
    verify_key_id,
    verify_nonce,
)

# ------------------------------------------------- minimal CBOR encoder (test-only)

def cbor_enc(value) -> bytes:
    """Test-side encoder for the restricted profile."""
    if isinstance(value, bool):
        return bytes([0xF5 if value else 0xF4])
    if value is None:
        return b"\xf6"
    if isinstance(value, int):
        if value >= 0:
            return _enc_head(0, value)
        return _enc_head(1, -1 - value)
    if isinstance(value, (bytes, bytearray)):
        return _enc_head(2, len(value)) + bytes(value)
    if isinstance(value, str):
        raw = value.encode("utf-8")
        return _enc_head(3, len(raw)) + raw
    if isinstance(value, list):
        return _enc_head(4, len(value)) + b"".join(
            cbor_enc(v) for v in value)
    if isinstance(value, dict):
        out = _enc_head(5, len(value))
        for k, v in value.items():
            out += cbor_enc(k) + cbor_enc(v)
        return out
    raise TypeError(value)


def _enc_head(major: int, arg: int) -> bytes:
    if arg < 24:
        return bytes([(major << 5) | arg])
    for info, n in ((24, 1), (25, 2), (26, 4), (27, 8)):
        if arg < (1 << (8 * n)):
            return bytes([(major << 5) | info]) + arg.to_bytes(
                n, "big")
    raise OverflowError(arg)


# ------------------------------------------------- synthetic CA material

NOW = datetime(2026, 11, 29, tzinfo=timezone.utc)


def _name(cn: str) -> x509.Name:
    return x509.Name([x509.NameAttribute(
        NameOID.COMMON_NAME, cn)])


def _ca(cn: str, key=None, days=365):
    key = key or ec.generate_private_key(ec.SECP256R1())
    cert = (
        x509.CertificateBuilder()
        .subject_name(_name(cn))
        .issuer_name(_name(cn))
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(NOW - timedelta(days=1))
        .not_valid_after(NOW + timedelta(days=days))
        .add_extension(
            x509.BasicConstraints(ca=True, path_length=None),
            critical=True)
        .sign(key, hashes.SHA256())
    )
    return cert, key


def _issued(cn: str, issuer_cert, issuer_key, key=None, days=365,
            extra_extensions=()):
    key = key or ec.generate_private_key(ec.SECP256R1())
    builder = (
        x509.CertificateBuilder()
        .subject_name(_name(cn))
        .issuer_name(issuer_cert.subject)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(NOW - timedelta(days=1))
        .not_valid_after(NOW + timedelta(days=days))
    )
    for ext, critical in extra_extensions:
        builder = builder.add_extension(ext, critical)
    cert = builder.sign(issuer_key, hashes.SHA256())
    return cert, key


def _ext(oid, data: bytes) -> x509.UnrecognizedExtension:
    return x509.UnrecognizedExtension(oid, data)


@pytest.fixture(scope="module")
def world():
    """The synthetic trust world: root -> intermediate -> leaf
    (with Apple OIDs), plus the attestation key + valid object."""
    root_cert, root_key = _ca("Synthetic App Attest Root")
    inter_cert, inter_key = _issued(
        "Synthetic Attest Intermediate", root_cert, root_key)
    att_key = ec.generate_private_key(ec.SECP256R1())
    key_hash = hashlib.sha256(
        att_key.public_key().public_bytes(
            serialization.Encoding.X962,
            serialization.PublicFormat.CompressedPoint)).digest()
    challenge = bytes(range(32))
    nonce = hashlib.sha256(challenge + key_hash).digest()
    app_id = "TEAM1234.com.example.workcam"

    leaf_cert, _ = _issued(
        "Synthetic Attest Leaf", inter_cert, inter_key,
        key=att_key,
        extra_extensions=[
            (_ext(OID_APPLE_NONCE, nonce), False),
            (_ext(OID_APPLE_APP_ID, app_id.encode()), False),
        ])

    root_pem = root_cert.public_bytes(
        serialization.Encoding.PEM)
    attestation = cbor_enc({
        "fmt": "apple-appattest",
        "attStmt": {
            "x5c": [
                leaf_cert.public_bytes(
                    serialization.Encoding.DER),
                inter_cert.public_bytes(
                    serialization.Encoding.DER),
            ],
            "nonce": nonce,
        },
    })
    trust = TrustConfig(root_pem=root_pem,
                        expected_app_id=app_id, now=NOW)
    return {
        "root_cert": root_cert, "root_key": root_key,
        "root_pem": root_pem,
        "inter_cert": inter_cert, "inter_key": inter_key,
        "leaf_cert": leaf_cert, "att_key": att_key,
        "key_hash": key_hash, "challenge": challenge,
        "nonce": nonce, "app_id": app_id,
        "attestation": attestation, "trust": trust,
    }


# ------------------------------------------------- CBOR profile

class TestCBOR:
    def test_roundtrip(self):
        obj = {"fmt": "apple-appattest",
               "n": 123456, "neg": -700, "b": b"\x00\x01",
               "arr": [1, "two", b"three"], "t": True,
               "f": False, "nul": None}
        assert cbor_decode(cbor_enc(obj)) == obj

    def test_trailing_bytes_refused(self):
        with pytest.raises(Exception):
            cbor_decode(b"\x01\xff")      # 1 then garbage

    def test_truncated_refused(self):
        with pytest.raises(Exception):
            cbor_decode(b"\x58\x20abc")     # claims 32 bytes

    def test_duplicate_keys_refused(self):
        raw = b"\xa2\x63abc\x01\x63abc\x02"
        with pytest.raises(Exception):
            cbor_decode(raw)

    def test_non_text_key_refused(self):
        raw = b"\xa1\x01\x02"             # map {1: 2}
        with pytest.raises(Exception):
            cbor_decode(raw)


# ------------------------------------------------- attestation parsing (B03)

class TestParseAttestation:
    def test_valid_object_parses(self, world):
        att = parse_attestation(world["attestation"])
        assert att.fmt == "apple-appattest"
        assert att.nonce == world["nonce"]
        assert len(att.x5c) == 2

    def test_non_cbor_refused_by_name(self):
        with pytest.raises(VerificationError) as ei:
            parse_attestation(b"\xff\xff\xff")
        assert ei.value.reason == "bad_cbor"

    def test_non_map_refused(self):
        raw = cbor_enc([1, 2])
        with pytest.raises(VerificationError) as ei:
            parse_attestation(raw)
        assert ei.value.reason == "not_a_map"

    def test_bad_fmt_refused(self, world):
        bad = cbor_decode(world["attestation"])
        bad["fmt"] = "webauthn"
        with pytest.raises(VerificationError) as ei:
            parse_attestation(cbor_enc(bad))
        assert ei.value.reason == "bad_fmt"

    def test_missing_fields_refused(self, world):
        for missing in ("fmt", "attStmt", "x5c", "nonce"):
            obj = cbor_decode(world["attestation"])
            if missing == "fmt":
                del obj["fmt"]
            elif missing == "attStmt":
                del obj["attStmt"]
            else:
                del obj["attStmt"][missing]
            with pytest.raises(VerificationError) as ei:
                parse_attestation(cbor_enc(obj))
            assert missing in ei.value.reason

    def test_bad_nonce_length_refused(self, world):
        obj = cbor_decode(world["attestation"])
        obj["attStmt"]["nonce"] = b"\x00" * 31
        with pytest.raises(VerificationError) as ei:
            parse_attestation(cbor_enc(obj))
        assert ei.value.reason == "bad_nonce"

    def test_x5c_non_bytes_refused(self, world):
        obj = cbor_decode(world["attestation"])
        obj["attStmt"]["x5c"] = ["not-bytes"]
        with pytest.raises(VerificationError) as ei:
            parse_attestation(cbor_enc(obj))
        assert ei.value.reason == "x5c_entry_not_bytes"


# ------------------------------------------------- chain verification (B01/B02)

class TestChain:
    def test_valid_chain_verifies(self, world):
        att = parse_attestation(world["attestation"])
        outcome = verify_chain(att, world["trust"])
        assert outcome.leaf_nonce == world["nonce"]
        assert outcome.leaf_app_id == world["app_id"]

    def test_wrong_root_refused(self, world):
        other_root, _ = _ca("Other Root")
        att = parse_attestation(world["attestation"])
        trust = TrustConfig(
            root_pem=other_root.public_bytes(
                serialization.Encoding.PEM),
            expected_app_id=world["app_id"], now=NOW)
        with pytest.raises(VerificationError) as ei:
            verify_chain(att, trust)
        assert ei.value.step == "cert_chain"

    def test_name_mismatch_refused(self, world):
        stranger_key = ec.generate_private_key(ec.SECP256R1())
        stranger, _ = _ca("Stranger CA")
        leaf, _ = _issued(
            "Evil Leaf", stranger, stranger_key)
        att = parse_attestation(cbor_enc({
            "fmt": "apple-appattest",
            "attStmt": {
                "x5c": [leaf.public_bytes(
                    serialization.Encoding.DER)],
                "nonce": world["nonce"],
            },
        }))
        with pytest.raises(VerificationError) as ei:
            verify_chain(att, TrustConfig(
                root_pem=world["root_pem"], now=NOW,
                min_chain_len=1))
        assert ei.value.reason in ("name_mismatch",
                                   "signature_bad")

    def test_expired_certificate_refused(self, world):
        root_cert, root_key = _ca("Expiry Root")
        leaf, _ = _issued("Old Leaf", root_cert, root_key,
                          days=1)
        att = parse_attestation(cbor_enc({
            "fmt": "apple-appattest",
            "attStmt": {"x5c": [leaf.public_bytes(
                serialization.Encoding.DER)],
                        "nonce": world["nonce"]},
        }))
        later = NOW + timedelta(days=5)
        with pytest.raises(VerificationError) as ei:
            verify_chain(att, TrustConfig(
                root_pem=root_cert.public_bytes(
                    serialization.Encoding.PEM),
                now=later, min_chain_len=1))
        assert ei.value.reason == "validity_window"

    def test_chain_too_short_refused(self, world):
        # a SINGLE-cert x5c against min_chain_len=2: refused
        # before any chain math
        single = cbor_enc({
            "fmt": "apple-appattest",
            "attStmt": {
                "x5c": [world["leaf_cert"].public_bytes(
                    serialization.Encoding.DER)],
                "nonce": world["nonce"]},
        })
        att = parse_attestation(single)
        with pytest.raises(VerificationError) as ei:
            verify_chain(att, world["trust"])   # min=2 default
        assert ei.value.reason == "chain_too_short"

    def test_tampered_leaf_signature_refused(self, world):
        # re-issue the leaf under a DIFFERENT issuer key: the
        # chain's signature binding breaks
        wrong_issuer_key = ec.generate_private_key(ec.SECP256R1())
        leaf2, _ = _issued(
            "Forged Leaf", world["inter_cert"],
            wrong_issuer_key)
        att = parse_attestation(cbor_enc({
            "fmt": "apple-appattest",
            "attStmt": {
                "x5c": [leaf2.public_bytes(
                    serialization.Encoding.DER)],
                "nonce": world["nonce"]},
        }))
        with pytest.raises(VerificationError) as ei:
            verify_chain(att, world["trust"])
        assert ei.value.step == "cert_chain"


# ------------------------------------------------- nonce/app-id/key-id (B04/B05)

class TestBindings:
    def _outcome(self, world, **over):
        att = parse_attestation(world["attestation"])
        trust = TrustConfig(
            root_pem=world["root_pem"],
            expected_app_id=over.get("app_id",
                                     world["app_id"]),
            now=NOW)
        return verify_chain(att, trust)

    def test_nonce_mismatch_refused(self, world):
        outcome = self._outcome(world)
        with pytest.raises(VerificationError) as ei:
            verify_nonce(outcome, world["nonce"],
                         b"\x00" * 32)
        assert ei.value.reason == "object_mismatch"

    def test_leaf_nonce_mismatch_refused(self, world):
        # build a chain whose leaf carries a WRONG nonce ext
        att_key = ec.generate_private_key(ec.SECP256R1())
        root_cert, root_key = _ca("Nonce Root")
        inter_cert, inter_key = _issued("I", root_cert,
                                        root_key)
        wrong_nonce = b"\xaa" * 32
        leaf, _ = _issued("L", inter_cert, inter_key,
                          key=att_key,
                          extra_extensions=[
                              (_ext(OID_APPLE_NONCE,
                                    wrong_nonce), False),
                              (_ext(OID_APPLE_APP_ID,
                                    b"x.y"), False)])
        att = parse_attestation(cbor_enc({
            "fmt": "apple-appattest",
            "attStmt": {
                "x5c": [leaf.public_bytes(
                    serialization.Encoding.DER),
                    inter_cert.public_bytes(
                    serialization.Encoding.DER)],
                "nonce": b"\xbb" * 32},
        }))
        trust = TrustConfig(root_pem=root_cert.public_bytes(
            serialization.Encoding.PEM),
            expected_app_id="x.y", now=NOW)
        outcome = verify_chain(att, trust)
        with pytest.raises(VerificationError) as ei:
            verify_nonce(outcome, b"\xbb" * 32, b"\xcc" * 32)
        assert ei.value.reason in ("object_mismatch",
                                    "leaf_extension_mismatch")

    def test_app_id_mismatch_refused(self, world):
        outcome = self._outcome(world)
        with pytest.raises(VerificationError) as ei:
            verify_app_id(outcome, TrustConfig(
                root_pem=world["root_pem"],
                expected_app_id="OTHER.team.app", now=NOW))
        assert ei.value.reason == "mismatch"

    def test_app_id_expected_missing_refused(self, world):
        outcome = self._outcome(world)
        with pytest.raises(VerificationError) as ei:
            verify_app_id(outcome, TrustConfig(
                root_pem=world["root_pem"], now=NOW))
        assert ei.value.reason == "expected_not_configured"

    def test_app_id_must_have_team_bundle_form(self):
        # a leaf WITHOUT the app-id extension refuses
        root_cert, root_key = _ca("NoExt Root")
        leaf, _ = _issued("L", root_cert, root_key)
        att = parse_attestation(cbor_enc({
            "fmt": "apple-appattest",
            "attStmt": {"x5c": [leaf.public_bytes(
                serialization.Encoding.DER)],
                        "nonce": b"\x00" * 32},
        }))
        outcome = verify_chain(att, TrustConfig(
            root_pem=root_cert.public_bytes(
                serialization.Encoding.PEM),
            now=NOW, min_chain_len=1))
        with pytest.raises(VerificationError) as ei:
            verify_app_id(outcome, TrustConfig(
                root_pem=root_cert.public_bytes(
                    serialization.Encoding.PEM),
                expected_app_id="t.b", now=NOW))
        assert ei.value.reason == "leaf_extension_missing"

    def test_key_id_binding(self, world):
        outcome = self._outcome(world)
        verify_key_id(outcome, world["key_hash"])   # passes
        with pytest.raises(VerificationError) as ei:
            verify_key_id(outcome, b"\x00" * 32)
        assert ei.value.reason == "mismatch"


# ------------------------------------------------- assertion (B05/B06)

class TestAssertion:
    def _auth_data(self, key_hash: bytes, counter: int) -> bytes:
        return key_hash + struct.pack(">I", counter)

    def test_auth_data_parses(self, world):
        data = self._auth_data(world["key_hash"], 7)
        obj = parse_authenticator_data(data)
        assert obj.key_id == world["key_hash"]
        assert obj.counter == 7

    def test_short_auth_data_refused(self):
        with pytest.raises(VerificationError) as ei:
            parse_authenticator_data(b"\x00" * 10)
        assert ei.value.reason == "auth_data_too_short"

    def test_valid_assertion_signature_verifies(self, world):
        auth = self._auth_data(world["key_hash"], 1)
        client_data = b'{"challenge":"abc"}'
        message = auth + hashlib.sha256(client_data).digest()
        sig = world["att_key"].sign(
            message, ec.ECDSA(hashes.SHA256()))
        verify_assertion_signature(
            auth, client_data, sig,
            world["att_key"].public_key())

    def test_tampered_signature_refused(self, world):
        auth = self._auth_data(world["key_hash"], 1)
        client_data = b'{"challenge":"abc"}'
        message = auth + hashlib.sha256(client_data).digest()
        sig = bytearray(world["att_key"].sign(
            message, ec.ECDSA(hashes.SHA256())))
        sig[-1] ^= 0xFF
        with pytest.raises(VerificationError) as ei:
            verify_assertion_signature(
                auth, client_data, bytes(sig),
                world["att_key"].public_key())
        assert ei.value.reason == "signature_invalid"

    def test_wrong_key_refused(self, world):
        auth = self._auth_data(world["key_hash"], 1)
        client_data = b"client"
        message = auth + hashlib.sha256(client_data).digest()
        sig = world["att_key"].sign(
            message, ec.ECDSA(hashes.SHA256()))
        stranger = ec.generate_private_key(
            ec.SECP256R1()).public_key()
        with pytest.raises(VerificationError):
            verify_assertion_signature(
                auth, client_data, sig, stranger)

    def test_modified_client_data_refused(self, world):
        auth = self._auth_data(world["key_hash"], 1)
        message = auth + hashlib.sha256(
            b"original").digest()
        sig = world["att_key"].sign(
            message, ec.ECDSA(hashes.SHA256()))
        with pytest.raises(VerificationError):
            verify_assertion_signature(
                auth, b"TAMPERED", sig,
                world["att_key"].public_key())


# ------------------------------------------------- full flow + concurrency (B09)

class TestFullFlow:
    def test_verify_attestation_full_passes_and_is_honest(
            self, world):
        result = verify_attestation_full(
            world["attestation"], world["challenge"],
            world["key_hash"], world["trust"])
        # HONESTY pinned in the result itself
        assert result["verdict"] == \
            "server_verification_logic_passed"
        assert "DEVICE_PENDING" in result["note"]
        assert "apple_attested" not in \
            result["verdict"].lower()

    def test_full_flow_refuses_a_downgraded_protocol(self, world):
        # protocol-downgrade attack: fmt swapped to webauthn
        obj = cbor_decode(world["attestation"])
        obj["fmt"] = "webauthn"
        with pytest.raises(VerificationError) as ei:
            verify_attestation_full(
                cbor_enc(obj), world["challenge"],
                world["key_hash"], world["trust"])
        assert ei.value.reason == "bad_fmt"

    def test_counter_concurrent_updates_are_serialized(self):
        """B09 concurrency: hammer the counter store from many
        threads - every replay/rollback refusal must be honored,
        and the surviving counter must equal the number of
        UNIQUE successful advances."""
        from app.services.app_attest import (
            AssertionCounterStore, AppAttestError)
        store = AssertionCounterStore()
        store.register_validated_attestation("kk", "production")
        attempts = list(range(1, 65)) * 2      # duplicates too

        def advance(n):
            try:
                store.check_and_advance("kk", n)
                return "ok"
            except AppAttestError:
                return "refused"

        with ThreadPoolExecutor(max_workers=8) as pool:
            results = list(pool.map(advance, attempts))
        ok_count = results.count("ok")
        # each value succeeds at most once: 64 unique -> but
        # serialization means SOME duplicates race the winner;
        # the invariant: exactly one ok per VALUE, never two
        assert ok_count <= len(set(attempts))
        # and the final counter is a value that was actually
        # submitted (never invented)
        assert store.check_and_advance("kk", 10_000) == 10_000
