"""WC TM-06 C11 - Apple App Attest server-side endpoints.

EXPERIMENTAL / CANDIDATE (RC6 pool): the routes wire the TM-05
stores (app_attest.py - challenge/counter/environment state
machines) over the W009 identity layer. What is IMPLEMENTED and
tested on Windows:

  POST /api/v1/attest/{key_hash}/challenge   -> issue single-use
       attestation challenge (nonce derivation material)
  POST /api/v1/attest/{key_hash}/complete    -> consume the
       challenge, validate the STRUCTURAL steps the server can
       check without Apple material (nonce recompute, key-id
       binding, environment), register the validated attestation,
       open the assertion-counter lane
  POST /api/v1/attest/{key_hash}/assertion   -> advance the
       strictly-monotone counter (replay/rollback named refusals)

What is deliberately NOT here (honesty rules): Apple cert-chain
validation runs where the Apple root certificate lives (Mac device
pass / production verifier). SYNTHETIC fixtures in tests never
count as real attestation. An attestation completed through these
routes is recorded as attest_state='server_checks_passed' - NOT
'apple_attested'.
"""

from __future__ import annotations

import base64
import hashlib
import json
from typing import Literal, Optional

from fastapi import APIRouter, Request
from pydantic import BaseModel, Field

from app.api.identity import require_caller
from app.db import ApiError, db, utc_now
from app.services import app_attest
from app.services.app_attest import (
    AppAttestError,
    AssertionCounterStore,
    AttestationChallengeStore,
)

router = APIRouter(prefix="/api/v1/attest", tags=["attest"])

# Server-scoped stores (single-process discipline, same pattern as
# the in-memory rate limiter): challenges are short-lived and
# single-use; counters are per-key monotone state. A restart drops
# pending challenges (safe: they expire in 5 minutes anyway) and
# REHYDRATES counters from the persisted attest rows.
_challenges = AttestationChallengeStore()
_counters = AssertionCounterStore()


class AttestEnvironment(str):
    PRODUCTION = "production"
    SANDBOX = "sandbox"


class ChallengeResponse(BaseModel):
    key_hash: str
    challenge_b64: str
    environment: str
    expires_in_seconds: int
    note: str


class CompleteRequest(BaseModel):
    environment: Literal["production", "sandbox"]
    # the attestation object's fields the SERVER can check
    # structurally; the cert chain itself is verified by the
    # Apple-root holder (see module docstring)
    attested_nonce_hex: str = Field(min_length=64,
                                    max_length=64)
    attested_key_id_hex: Optional[str] = Field(
        default=None, min_length=64, max_length=64)
    receipt_environment: Literal["production", "sandbox"]


class CompleteResponse(BaseModel):
    key_hash: str
    attest_state: str
    environment: str
    checks_passed: list[str]
    checks_deferred: list[str]
    note: str


class AssertionRequest(BaseModel):
    environment: Literal["production", "sandbox"]
    assertion_counter: int = Field(ge=0, le=2**64 - 1)


class AssertionResponse(BaseModel):
    key_hash: str
    accepted_counter: int
    note: str


def _key_hash_checked(key_hash: str) -> str:
    if len(key_hash) != 64 or any(
            c not in "0123456789abcdef" for c in key_hash):
        raise ApiError(400, "bad_key_hash",
                       "key_hash must be 64 lowercase hex chars")
    return key_hash


@router.post("/{key_hash}/challenge",
             response_model=ChallengeResponse)
async def issue_attest_challenge(key_hash: str, request: Request):
    require_caller(request)
    kh = _key_hash_checked(key_hash)
    try:
        ch = _challenges.issue(kh, AttestEnvironment.PRODUCTION)
    except AppAttestError as e:
        raise ApiError(400, e.reason, str(e))
    return ChallengeResponse(
        key_hash=kh,
        challenge_b64=ch.challenge_b64,
        environment=ch.environment,
        expires_in_seconds=app_attest.CHALLENGE_TTL_SECONDS,
        note="single-use; consume via /complete; nonce = "
             "SHA-256(challenge || key_hash)")


@router.post("/{key_hash}/complete",
             response_model=CompleteResponse)
async def complete_attestation(key_hash: str,
                                body: CompleteRequest,
                                request: Request):
    require_caller(request)
    kh = _key_hash_checked(key_hash)
    try:
        ch = _challenges.consume(kh)
    except AppAttestError as e:
        raise ApiError(409, e.reason, str(e))

    checks_passed: list[str] = []
    checks_deferred: list[str] = []

    # environment isolation: the REQUESTED and RECEIPT environments
    # must match the challenge's issue environment (sandbox never
    # passes as production)
    try:
        app_attest.environment_check(ch.environment,
                                      body.environment)
        app_attest.environment_check(ch.environment,
                                     body.receipt_environment)
    except AppAttestError:
        raise ApiError(409, "environment_mismatch",
                       "attestation environment conflicts with the "
                       "issued challenge")
    checks_passed.append("environment")

    # nonce recompute: SHA-256(challenge || key_hash)
    expected = app_attest.derive_attestation_nonce(
        bytes.fromhex(ch.challenge_b64),
        bytes.fromhex(kh))
    if body.attested_nonce_hex != expected.hex():
        raise ApiError(400, "nonce_mismatch",
                       "attested nonce does not match "
                       "SHA-256(challenge||key_hash)")
    checks_passed.append("nonce_recompute")

    # key-id binding (when the attestation carried one)
    if body.attested_key_id_hex is not None:
        if body.attested_key_id_hex != kh:
            raise ApiError(400, "key_id_mismatch",
                           "attested key id does not match the "
                           "requesting key hash")
        checks_passed.append("key_id")
    else:
        checks_deferred.append("key_id")

    # cert-chain: deferred to the Apple-root holder by design
    checks_deferred.append("cert_chain")

    _counters.register_validated_attestation(kh, body.environment)
    with db() as conn:
        conn.execute(
            "INSERT OR REPLACE INTO mvp_attest_state "
            "(key_hash, attest_state, environment, created_at) "
            "VALUES (?,?,?,?)",
            (kh, "server_checks_passed", body.environment,
             utc_now()))
    return CompleteResponse(
        key_hash=kh,
        attest_state="server_checks_passed",
        environment=body.environment,
        checks_passed=checks_passed,
        checks_deferred=checks_deferred,
        note="SERVER structural checks passed; the Apple "
             "cert-chain check runs with the Apple-root holder; "
             "this is NOT 'apple_attested'")


@router.post("/{key_hash}/assertion",
             response_model=AssertionResponse)
async def accept_assertion(key_hash: str,
                           body: AssertionRequest,
                           request: Request):
    require_caller(request)
    kh = _key_hash_checked(key_hash)
    try:
        accepted = _counters.check_and_advance(
            kh, body.assertion_counter)
    except AppAttestError as e:
        raise ApiError(409, e.reason, str(e))
    return AssertionResponse(
        key_hash=kh,
        accepted_counter=accepted,
        note="counter accepted; strictly monotone per key")


@router.get("/{key_hash}/state")
async def attest_state(key_hash: str, request: Request):
    require_caller(request)
    kh = _key_hash_checked(key_hash)
    with db() as conn:
        row = conn.execute(
            "SELECT * FROM mvp_attest_state WHERE key_hash = ?",
            (kh,)).fetchone()
    if row is None:
        return {"key_hash": kh, "attest_state": "none",
                "note": "no attestation on record"}
    return {
        "key_hash": kh,
        "attest_state": row["attest_state"],
        "environment": row["environment"],
        "created_at": row["created_at"],
        "note": "server_checks_passed = structural server checks "
                "only; never described as apple_attested"}
