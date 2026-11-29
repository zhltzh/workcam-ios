"""WC TM-06 C11 / RC2 B10 - Apple App Attest server-side endpoints.

EXPERIMENTAL / CANDIDATE (RC6 pool): the routes wire the TM-05
stores (app_attest.py) + the RC2 Apple-official verification
logic (attest_verification.py) over the W009 identity layer.

  POST /api/v1/attest/{key_hash}/challenge   -> issue single-use
       attestation challenge (nonce derivation material)
  POST /api/v1/attest/{key_hash}/complete    -> consume the
       challenge, validate the STRUCTURAL steps (nonce recompute,
       key-id binding, environment), open the counter lane
  POST /api/v1/attest/{key_hash}/attestation -> RC2 B10: the FULL
       Apple-official verification over the raw CBOR attestation
       object (chain/nonce/app-id/key-id, trust root CONFIGURED
       via WORKCAM_ATTEST_ROOT_PEM; unconfigured -> named refusal)
  POST /api/v1/attest/{key_hash}/assertion   -> full signed form
       (authenticator_data + client_data + signature verified
       under the attested key; counter from authData) with the
       structural counter-only shape kept as the documented test
       path
  GET  /api/v1/attest/{key_hash}/state       -> persisted state

Honesty: the recorded state can only ever be
server_checks_passed (v16 CHECK + v17 unchanged vocabulary).
Completing the verification LOGIC (synthetic-proven) is NOT a
device attestation; APPLE_ATTESTED requires the real Apple root
plus a real device pass (a joint review, never this file).
"""

from __future__ import annotations

import base64
import hashlib
import json
from pathlib import Path
from typing import Literal, Optional

from fastapi import APIRouter, Request
from pydantic import BaseModel, Field

from app.api.identity import require_caller
from app.db import ApiError, db, utc_now
from app.services import app_attest
from app.services import attest_verification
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
    # RC2 B06/B10: full Apple-official assertion verification.
    # When the signature material is present the endpoint runs
    # parse_authenticator_data + verify_assertion_signature; the
    # counter-only shape remains ONLY as the documented structural
    # test path (real device sessions MUST send the full form).
    authenticator_data_b64: Optional[str] = None
    client_data_b64: Optional[str] = None
    signature_b64: Optional[str] = None


class AssertionResponse(BaseModel):
    key_hash: str
    accepted_counter: int
    signature_verified: bool = False
    note: str


class FullAttestationRequest(BaseModel):
    """RC2 B10: the FULL Apple attestation object (raw CBOR bytes)
    plus the environment. Runs the complete Apple-official
    verification logic (B01-B06) against the CONFIGURED trust
    root."""
    environment: Literal["production", "sandbox"]
    attestation_object_b64: str = Field(min_length=1)


class FullAttestationResponse(BaseModel):
    key_hash: str
    attest_state: str
    environment: str
    checks_passed: list[str]
    note: str


def _key_hash_checked(key_hash: str) -> str:
    if len(key_hash) != 64 or any(
            c not in "0123456789abcdef" for c in key_hash):
        raise ApiError(400, "bad_key_hash",
                       "key_hash must be 64 lowercase hex chars")
    return key_hash


def _trust_config() -> attest_verification.TrustConfig:
    """RC2 B01/B02: the trust root is CONFIGURATION, never code.
    WORKCAM_ATTEST_ROOT_PEM = the root certificate (PEM text or a
    path to one); WORKCAM_ATTEST_APP_ID = 'team.bundle'.
    Unconfigured -> named refusal (never a silent fallback)."""
    import os
    root = os.environ.get("WORKCAM_ATTEST_ROOT_PEM")
    if root:
        candidate = Path(root)
        if candidate.is_file():
            root = candidate.read_text(encoding="utf-8")
        root_bytes = root.encode("utf-8")
    else:
        raise ApiError(409, "trust_root_not_configured",
                       "the full-logic attestation endpoint requires "
                       "WORKCAM_ATTEST_ROOT_PEM (the Apple App Attest "
                       "root in production; a test root in tests) - "
                       "refusing rather than degrading")
    return attest_verification.TrustConfig(
        root_pem=root_bytes,
        expected_app_id=os.environ.get("WORKCAM_ATTEST_APP_ID"),
    )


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


@router.post("/{key_hash}/attestation",
             response_model=FullAttestationResponse)
async def submit_full_attestation(key_hash: str,
                                  body: FullAttestationRequest,
                                  request: Request):
    """RC2 B10: FULL Apple-official attestation verification over
    the raw CBOR object. Runs every B01-B06 step; the trust root
    comes from configuration (never hardcoded). The recorded
    state stays server_checks_passed - completing the LOGIC does
    not make a device attested; that requires the REAL root plus
    a REAL device pass (joint review)."""
    require_caller(request)
    kh = _key_hash_checked(key_hash)

    # the trust root is an environment-level precondition: check
    # it BEFORE consuming a challenge (a misconfigured deployment
    # should refuse without burning single-use state)
    trust = _trust_config()

    # consume the challenge the client's nonce derives from
    try:
        ch = _challenges.consume(kh)
    except AppAttestError as e:
        raise ApiError(409, e.reason, str(e))

    import base64 as _b64
    try:
        raw = _b64.b64decode(body.attestation_object_b64,
                             validate=True)
    except Exception:
        raise ApiError(400, "bad_attestation_object",
                       "attestation_object_b64 is not valid base64")
    if not raw:
        raise ApiError(400, "bad_attestation_object",
                       "attestation object is empty")
    # environment isolation rides the challenge, as /complete
    try:
        app_attest.environment_check(ch.environment,
                                     body.environment)
    except AppAttestError:
        raise ApiError(409, "environment_mismatch",
                       "attestation environment conflicts with the "
                       "issued challenge")

    try:
        result = attest_verification.verify_attestation_full(
            raw_attestation=raw,
            challenge=bytes.fromhex(ch.challenge_b64),
            key_hash=bytes.fromhex(kh),
            trust=trust)
    except attest_verification.VerificationError as e:
        # every protocol refusal is a typed 409/400 with the
        # step name - never swallowed, never degraded
        status = 409 if e.step in ("cert_chain",) else 400
        raise ApiError(status, e.reason,
                       f"{e.step}: {e.detail or e.reason}")

    # counter lane opens only after the full verification passed
    _counters.register_validated_attestation(kh, body.environment)
    with db() as conn:
        conn.execute(
            "INSERT OR REPLACE INTO mvp_attest_state "
            "(key_hash, attest_state, environment, created_at, "
            "attestation_object_b64, verified_checks, "
            "attested_key_pub_b64) "
            "VALUES (?,?,?,?,?,?,?)",
            (kh, "server_checks_passed", body.environment,
             utc_now(), body.attestation_object_b64,
             ",".join(result["steps"]),
             result.get("attested_key_pub_b64")))
    return FullAttestationResponse(
        key_hash=kh,
        attest_state="server_checks_passed",
        environment=body.environment,
        checks_passed=result["steps"],
        note="Apple-official verification LOGIC passed "
             "(attestation object, cert chain, nonce, app id, "
             "key id) against the CONFIGURED trust root; "
             "state remains server_checks_passed - a real "
             "device pass with the real Apple root is required "
             "for anything beyond it; NOT 'apple_attested'")


@router.post("/{key_hash}/assertion",
              response_model=AssertionResponse)
async def accept_assertion(key_hash: str,
                           body: AssertionRequest,
                           request: Request):
    require_caller(request)
    kh = _key_hash_checked(key_hash)

    signature_verified = False
    counter = body.assertion_counter
    if (body.authenticator_data_b64 is not None
            or body.client_data_b64 is not None
            or body.signature_b64 is not None):
        # full Apple-official form: all three fields required
        if not (body.authenticator_data_b64
                and body.client_data_b64
                and body.signature_b64):
            raise ApiError(400, "incomplete_assertion_form",
                           "the full assertion form requires "
                           "authenticator_data_b64, client_data_b64 "
                           "and signature_b64 together")
        import base64 as _b64
        try:
            auth = _b64.b64decode(body.authenticator_data_b64,
                                  validate=True)
            client = _b64.b64decode(body.client_data_b64,
                                    validate=True)
            sig = _b64.b64decode(body.signature_b64,
                                 validate=True)
        except Exception:
            raise ApiError(400, "bad_assertion_material",
                           "assertion fields are not valid base64")
        # the authData's keyId must BE this key hash
        try:
            parsed = attest_verification \
                .parse_authenticator_data(auth)
        except attest_verification.VerificationError as e:
            raise ApiError(400, e.reason, e.detail or e.reason)
        if parsed.key_id.hex() != kh:
            raise ApiError(400, "assertion_key_id_mismatch",
                           "authenticator data key id does not "
                           "match the requesting key hash")
        counter = parsed.counter
        # RC2-S01 DOUBLE-KEY FIX: assertions are signed by the
        # DEDICATED App Attest key whose public key is exposed
        # ONLY via the attestation chain - on real devices it is
        # NEVER the enrolled photo-signing key. Verify under the
        # ATTESTD key persisted at /attestation time (v18).
        with db() as conn:
            row = conn.execute(
                "SELECT attested_key_pub_b64 FROM "
                "mvp_attest_state WHERE key_hash = ?",
                (kh,)).fetchone()
        if row is None or not row["attested_key_pub_b64"]:
            raise ApiError(409, "attestation_not_validated",
                           "assertion verification requires a "
                           "completed attestation (the attested "
                           "key is only known via its chain)")
        from cryptography.hazmat.primitives.asymmetric import ec
        try:
            key = ec.EllipticCurvePublicKey.from_encoded_point(
                ec.SECP256R1(),
                _b64.b64decode(row["attested_key_pub_b64"]))
        except Exception:
            raise ApiError(409, "attested_key_unusable",
                           "persisted attested key cannot be "
                           "loaded")
        try:
            attest_verification.verify_assertion_signature(
                auth_data=auth, client_data=client,
                signature=sig, attested_key=key)
        except attest_verification.VerificationError as e:
            raise ApiError(409, e.reason, e.detail or e.reason)
        signature_verified = True
    else:
        # S01.09 isolation: the counter-only structural form is a
        # TEST path. Production must never be able to skip
        # signature verification - refuse unless the explicit
        # test-only gate is set.
        import os
        if not os.environ.get(
                "WORKCAM_ATTEST_ALLOW_STRUCTURAL_ASSERTIONS"):
            raise ApiError(
                409, "structural_assertions_disabled",
                "the counter-only assertion form is a test path; "
                "production assertions must carry "
                "authenticator_data + client_data + signature "
                "(set WORKCAM_ATTEST_ALLOW_STRUCTURAL_ASSERTIONS "
                "only in tests)")

    try:
        accepted = _counters.check_and_advance(kh, counter)
    except AppAttestError as e:
        raise ApiError(409, e.reason, str(e))
    note = ("assertion signature verified under the attested "
            "key; counter strictly monotone"
            if signature_verified else
            "counter accepted (structural test form, gate set); "
            "strictly monotone per key")
    return AssertionResponse(
        key_hash=kh,
        accepted_counter=accepted,
        signature_verified=signature_verified,
        note=note)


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
        "verified_checks": row["verified_checks"] or "",
        "has_attestation_object": bool(
            row["attestation_object_b64"]),
        "note": "server_checks_passed = the server's verification "
                "logic passed (structural or full-Apple-official "
                "against the configured root); never described as "
                "apple_attested"}
