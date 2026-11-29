"""RC2-SPRINT-03 S01.06/S01.07/S01.08: the double-key BINDING
CANDIDATE protocol (ISOLATED techlab candidate - nothing in
production reads the candidate table; promotion needs the joint
review).

THE CLAIM STRUCTURE (per the audit's red lines - four separate
proofs, never conflated):
  1. photo-signature math validity      -> the existing v1.1/v2
     signature service (independent chain, unchanged)
  2. App Attest verification result     -> attest_verification +
     the /attestation endpoint (independent chain)
  3. the BINDING between the two keys   -> THIS module: an App
     Attest assertion whose clientData commits to the enrolled
     photo-signing public key + a server challenge
  4. hardware origin of the photo key  -> NOT PROVEN BY THIS
     BINDING, ever. The binding proves the App Attest key holder
     endorsed the photo key AT A MOMENT; it says nothing about
     where the photo key lives (Secure Enclave origin is a
     separate device-side fact).

Domain separation: binding clientData always carries
"binding_type":"photo-pubkey"; a binding assertion can never be
replayed as a generic assertion (the endpoint lane ignores the
field, this module REQUIRES it) and vice versa.

Replay defense: the server challenge is single-use at the
ENDPOINT layer (issue_challenge); here the recorded challenge
hex is compared against the clientData's challenge claim -
a binding cannot be re-recorded with an old challenge.
"""

from __future__ import annotations

import base64
import hashlib
import json
import secrets
from dataclasses import dataclass

from app.services.attest_verification import (
    VerificationError,
    parse_authenticator_data,
    verify_assertion_signature,
)


class BindingError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


BINDING_TYPE = "photo-pubkey"


def binding_client_data(photo_key_pub_b64: str,
                        server_challenge_hex: str) -> bytes:
    """The canonical binding message body. Deterministic JSON so
    both sides can reconstruct the exact bytes."""
    return json.dumps({
        "binding_type": BINDING_TYPE,
        "photo_pub_key": photo_key_pub_b64,
        "challenge": server_challenge_hex,
    }, sort_keys=True, separators=(",", ":")).encode("utf-8")


@dataclass(frozen=True)
class BindingRecord:
    binding_id: str
    device_token: str
    photo_key_pub_b64: str
    attested_key_hash: str
    server_challenge_hex: str
    binding_state: str
    bound_at: str


def verify_binding(auth_data: bytes,
                   client_data: bytes,
                   signature: bytes,
                   attested_key,
                   expected_photo_key_pub_b64: str,
                   expected_challenge_hex: str,
                   expected_key_hash_hex: str) -> dict:
    """Verify a BINDING assertion. Every mismatch is a named
    refusal; on success the caller persists a candidate row
    (record_binding). Returns the proof-separated result - the
    honest display contract needs exactly these four rows."""
    # domain separation FIRST: the wrong binding_type is not a
    # binding, and a generic assertion body is refused here
    try:
        parsed_client = json.loads(client_data.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as e:
        raise BindingError("client_data_not_json", str(e))
    if parsed_client.get("binding_type") != BINDING_TYPE:
        raise BindingError(
            "wrong_binding_type",
            str(parsed_client.get("binding_type")))
    if parsed_client.get("photo_pub_key") != \
            expected_photo_key_pub_b64:
        raise BindingError("photo_key_mismatch",
                           "committed photo key != enrolled key")
    if parsed_client.get("challenge") != expected_challenge_hex:
        raise BindingError("challenge_mismatch",
                           "committed challenge != issued")

    # the authData keyId must be the ATTESTD key's id
    assertion = parse_authenticator_data(auth_data)
    if assertion.key_id.hex() != expected_key_hash_hex:
        raise BindingError("assertion_key_id_mismatch")

    # Apple's assertion rule: authData || SHA256(clientData)
    verify_assertion_signature(
        auth_data=auth_data, client_data=client_data,
        signature=signature, attested_key=attested_key)

    return {
        "verdict": "binding_logic_passed",
        "proves": "the App Attest key holder endorsed this "
                  "enrolled photo-signing public key at this "
                  "challenge moment",
        "does_NOT_prove": "hardware origin of the photo key; "
                          "photo-signature validity (independent "
                          "claims, verified by their own chains)",
        "binding_type": BINDING_TYPE,
    }


def record_binding(device_token: str,
                   photo_key_pub_b64: str,
                   attested_key_hash: str,
                   server_challenge_hex: str,
                   bound_at: str,
                   conn) -> BindingRecord:
    """Persist a CANDIDATE binding row (the caller owns the db
    connection/transaction - atomic with the endpoint's own
    writes). Rebinding the SAME photo key under the SAME attested
    key is idempotent (refresh); a REVOKED binding can never be
    re-recorded (revocation is terminal, like key retirement)."""
    prior = conn.execute(
        "SELECT binding_state FROM "
        "mvp_key_binding_candidates "
        "WHERE device_token = ? AND photo_key_pub_b64 = ? "
        "AND attested_key_hash = ?",
        (device_token, photo_key_pub_b64,
         attested_key_hash)).fetchone()
    if prior is not None:
        if prior["binding_state"] == "candidate_revoked":
            raise BindingError(
                "binding_revoked",
                "this key pair's binding was revoked - it cannot "
                "be re-established (re-bind with a NEW attestation "
                "of a rotated key instead)")
        # refresh: same pair re-bound -> update the challenge/time
        conn.execute(
            "UPDATE mvp_key_binding_candidates SET "
            "server_challenge_hex = ?, bound_at = ?, revoked_at = "
            "NULL WHERE device_token = ? AND photo_key_pub_b64 = ? "
            "AND attested_key_hash = ?",
            (server_challenge_hex, bound_at, device_token,
             photo_key_pub_b64, attested_key_hash))
        return BindingRecord(
            binding_id=_binding_id(device_token, photo_key_pub_b64,
                                   attested_key_hash),
            device_token=device_token,
            photo_key_pub_b64=photo_key_pub_b64,
            attested_key_hash=attested_key_hash,
            server_challenge_hex=server_challenge_hex,
            binding_state="candidate_bound",
            bound_at=bound_at)

    binding_id = _binding_id(device_token, photo_key_pub_b64,
                             attested_key_hash)
    conn.execute(
        "INSERT INTO mvp_key_binding_candidates "
        "(binding_id, device_token, photo_key_pub_b64, "
        "attested_key_hash, server_challenge_hex, binding_state, "
        "bound_at) VALUES (?,?,?,?,?,'candidate_bound',?)",
        (binding_id, device_token, photo_key_pub_b64,
         attested_key_hash, server_challenge_hex, bound_at))
    return BindingRecord(
        binding_id=binding_id, device_token=device_token,
        photo_key_pub_b64=photo_key_pub_b64,
        attested_key_hash=attested_key_hash,
        server_challenge_hex=server_challenge_hex,
        binding_state="candidate_bound", bound_at=bound_at)


def revoke_binding(device_token: str, photo_key_pub_b64: str,
                   conn) -> bool:
    """Revocation is terminal for that key pair (see above)."""
    prior = conn.execute(
        "SELECT binding_state FROM "
        "mvp_key_binding_candidates "
        "WHERE device_token = ? AND photo_key_pub_b64 = ?",
        (device_token, photo_key_pub_b64)).fetchone()
    if prior is None or prior["binding_state"] == \
            "candidate_revoked":
        return False
    from app.db import utc_now
    conn.execute(
        "UPDATE mvp_key_binding_candidates SET "
        "binding_state = 'candidate_revoked', revoked_at = ? "
        "WHERE device_token = ? AND photo_key_pub_b64 = ?",
        (utc_now(), device_token, photo_key_pub_b64))
    return True


def lookup_binding(device_token: str, conn):
    """History query: all candidate bindings for a device, newest
    last - the auditable trail of key-pair relationships."""
    rows = conn.execute(
        "SELECT * FROM mvp_key_binding_candidates "
        "WHERE device_token = ? ORDER BY bound_at ASC",
        (device_token,)).fetchall()
    return [dict(r) for r in rows]


def _binding_id(device_token: str, photo_pub: str,
                attested_hash: str) -> str:
    return hashlib.sha256(
        (device_token + "|" + photo_pub + "|"
         + attested_hash).encode("utf-8")).hexdigest()[:32]
