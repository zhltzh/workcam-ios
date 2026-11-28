"""TM-05 C07: App Attest SERVER-SIDE VERIFICATION PREP.

What this module IS:
  The server contract + state machine for Apple App Attest
  (attestation + assertion), building on the existing challenge
  infrastructure (device_identity.issue_challenge). It owns:

    - attestation challenge management (nonce derived from the
      SERVER-ISSUED challenge + key hash, single-use, expiring)
    - environment isolation (sandbox attestations NEVER mix with
      production records; the environment is a stored, checked fact)
    - assertion counter anti-replay (strictly monotone per key;
      a replayed or rolled-back counter is a named refusal)
    - the verification-step contract: the exact checks the Apple
      flow requires, each with a named outcome, so Mac + the backend
      implement against one spec

What this module is NOT (the honesty rules):
  - It does NOT contain Apple root CA material and does NOT
    perform real certificate-chain validation. The attestation
    cert chain verification runs where the Apple root cert +
    device records live (Mac device pass / the production
    deploy). Synthetic test fixtures are labeled SYNTHETIC and are
    never described as device attestation.
  - Counter/challenge state here is the backend half; the device
    half (generating assertions) is Apple-only.
"""

from __future__ import annotations

import hashlib
import secrets
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone

ENVIRONMENTS = {"production", "sandbox"}

CHALLENGE_TTL_SECONDS = 60 * 5
MAX_CLOCK_SKEW_SECONDS = 15


class AppAttestError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


# ------------------------------------------------------ challenges

def derive_attestation_nonce(server_challenge: bytes,
                             key_hash: bytes) -> bytes:
    """The attestation nonce is SHA-256(challenge || key_hash) per
    Apple's spec - the device signs over it, the server recomputes
    and compares. Single source for both sides."""
    return hashlib.sha256(server_challenge + key_hash).digest()


@dataclass
class AttestationChallenge:
    challenge_b64: str
    key_hash_hex: str
    environment: str
    issued_at: datetime
    expires_at: datetime
    consumed: bool = False


class AttestationChallengeStore:
    """Single-use, expiring attestation challenges. Same discipline
    as mvp_auth_challenges: a restart never admits a stale one."""

    def __init__(self, clock=None):
        self._clock = clock or (lambda: datetime.now(timezone.utc))
        self._by_key: dict[str, AttestationChallenge] = {}

    def issue(self, key_hash_hex: str,
              environment: str) -> AttestationChallenge:
        if environment not in ENVIRONMENTS:
            raise AppAttestError("unknown_environment", environment)
        if len(key_hash_hex) != 64:
            raise AppAttestError("bad_key_hash",
                                "key hash must be sha-256 hex")
        now = self._clock()
        challenge = secrets.token_bytes(32)
        record = AttestationChallenge(
            challenge_b64=challenge.hex(),
            key_hash_hex=key_hash_hex,
            environment=environment,
            issued_at=now,
            expires_at=now + timedelta(seconds=CHALLENGE_TTL_SECONDS))
        self._by_key[key_hash_hex] = record
        return record

    def consume(self, key_hash_hex: str) -> AttestationChallenge:
        """Take the challenge out (single-use). Raises named
        refusals for every failure mode."""
        record = self._by_key.get(key_hash_hex)
        if record is None:
            raise AppAttestError("no_challenge_issued")
        if record.consumed:
            raise AppAttestError("challenge_already_used")
        if self._clock() > record.expires_at + timedelta(
                seconds=MAX_CLOCK_SKEW_SECONDS):
            raise AppAttestError("challenge_expired")
        record.consumed = True
        return record


# -------------------------------------------------- counters (replay)

@dataclass
class AssertionCounter:
    environment: str
    last_counter: int | None = None
    attest_validated_at: datetime | None = None


class AssertionCounterStore:
    """Strictly-monotone assertion counters per attested key.
    Replays and rollbacks are named refusals - the FIRST line of
    assertion replay defense."""

    def __init__(self):
        self._by_key: dict[str, AssertionCounter] = {}

    def register_validated_attestation(
            self, key_hash_hex: str, environment: str,
            at: datetime | None = None) -> None:
        if environment not in ENVIRONMENTS:
            raise AppAttestError("unknown_environment", environment)
        self._by_key[key_hash_hex] = AssertionCounter(
            environment=environment,
            last_counter=None,
            attest_validated_at=at or datetime.now(timezone.utc))

    def check_and_advance(self, key_hash_hex: str,
                          assertion_counter: int) -> int:
        """Advance to a new counter value. Refuses: unknown key,
        unvalidated attestation, replay, rollback."""
        record = self._by_key.get(key_hash_hex)
        if record is None:
            raise AppAttestError("attestation_not_validated")
        if record.attest_validated_at is None:
            raise AppAttestError("attestation_not_validated")
        if record.last_counter is not None:
            if assertion_counter == record.last_counter:
                raise AppAttestError("assertion_counter_replay")
            if assertion_counter < record.last_counter:
                raise AppAttestError("assertion_counter_rollback")
        record.last_counter = assertion_counter
        return assertion_counter


# ---------------------------------------------- environment isolation

def environment_check(stored: str, incoming: str) -> None:
    """Sandbox and production records NEVER mix: an assertion for
    a sandbox-attested key cannot be served as production and vice
    versa. Named refusal, no silent coercion."""
    if stored not in ENVIRONMENTS or incoming not in ENVIRONMENTS:
        raise AppAttestError("unknown_environment",
                            f"{stored}/{incoming}")
    if stored != incoming:
        raise AppAttestError(
            "environment_mismatch",
            f"key attested in {stored}, assertion claims {incoming}")


# --------------------------------------- the verification contract

ATTESTATION_STEPS = [
    # (step, owner, what it proves, failure name)
    ("challenge", "server",
     "the nonce derives from a server-issued, single-use, "
     "unexpired challenge",
     "challenge_expired / challenge_already_used / no_challenge"),
    ("cert_chain", "apple-root-holder",
     "the attestation certificate chains to the Apple App Attest "
     "root CA (material lives with the verifier, not in this repo)",
     "cert_chain_invalid"),
    ("nonce_recompute", "server",
     "recomputed SHA-256(challenge||key_hash) matches the "
     "attested nonce",
     "nonce_mismatch"),
    ("key_id", "server",
     "the attested key id equals the requesting key's hash",
     "key_id_mismatch"),
    ("environment", "server",
     "the receipt's environment matches the stored one "
     "(sandbox never passes as production)",
     "environment_mismatch"),
    ("receipt_flags", "verifier",
     "the receipt is marked valid (not revoked/pre-triggered)",
     "receipt_invalid"),
]

ASSERTION_STEPS = [
    ("counter", "server",
     "strictly monotone per key - replay and rollback refused",
     "assertion_counter_replay / assertion_counter_rollback"),
    ("challenge_in_request", "server",
     "the request carried a fresh server challenge; the assertion "
     "signs over it",
     "challenge_mismatch"),
    ("signature", "crypto",
     "the assertion signature verifies under the attested key",
     "signature_invalid"),
    ("environment", "server",
     "assertion environment equals the attested environment",
     "environment_mismatch"),
]


def verification_contract() -> dict:
    """The machine-readable contract Mac + backend implement
    against. PROOF SEPARATION is explicit: each step names what it
    does and does NOT prove."""
    return {
        "attestation": [
            {"step": s, "owner": o, "proves": p, "failure": f}
            for s, o, p, f in ATTESTATION_STEPS],
        "assertion": [
            {"step": s, "owner": o, "proves": p, "failure": f}
            for s, o, p, f in ASSERTION_STEPS],
        "distinct_claims": {
            "file_integrity": "bytes unchanged (sha256) - unrelated",
            "signature_validity": "math over the attested key",
            "hardware_key_origin": "Apple cert chain says the key "
                                   "lives in the Secure Enclave",
            "device_attestation": "Apple attested the app+device "
                                  "AT REGISTRATION TIME",
            "time_source": "server anchors, device claims "
                           "separately",
            "location_quality": "CaptureContext freshness, "
                                "separately",
        },
        "synthetic_fixtures_note": "test fixtures in this repo are "
                                   "SYNTHETIC and prove nothing "
                                   "about any real device",
    }
