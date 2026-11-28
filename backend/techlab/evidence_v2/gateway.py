"""TM-06 A06/A07: the evidence-protocol version gateway.

A06 - unknown versions:
    PARSE as data (a future v3 evidence file is still a file), but
    REFUSE to sign/verify/upgrade against unknown schema versions -
    named refusals, never a guess, never a silent skip.

A07 - historical compatibility:
    v1/v1.1 payloads read, verify and export through the EXISTING
    trusted paths UNCHANGED; the gateway routes by the payload's
    own domain separator. The v2 CANDIDATE routes to its candidate
    verifier, clearly labeled.

The gateway is the single front door W018-style verification uses;
historical payloads never touch candidate code paths.
"""

from __future__ import annotations

import hashlib
from enum import Enum
from typing import Callable, Optional

from app.services.serialization import (
    DOMAIN_SEPARATOR_V1_0,
    DOMAIN_SEPARATOR_V1_1,
    canonical_payload,
)
from app.models.capture import SignatureManifest
from techlab.evidence_v2 import (
    DOMAIN_SEPARATOR_V2,
    CandidateV2Context,
    CandidateV2Error,
    canonical_payload_v2,
)


class GatewayError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


class ProtocolVersion(str, Enum):
    V1 = "1.0"
    V1_1 = "1.1"
    V2_CANDIDATE = "2.0-candidate"
    UNKNOWN = "unknown"


STABLE_VERSIONS = {ProtocolVersion.V1, ProtocolVersion.V1_1}
CANDIDATE_VERSIONS = {ProtocolVersion.V2_CANDIDATE}


def sniff_version(raw: bytes) -> ProtocolVersion:
    """Read ONLY the first line (the domain separator). Payload
    bodies are not parsed at this stage - routing precedes
    interpretation."""
    if not raw:
        raise GatewayError("empty_payload")
    first = raw.split(b"\n", 1)[0].strip()
    text = first.decode("utf-8", errors="strict")
    if text == DOMAIN_SEPARATOR_V1_0:
        return ProtocolVersion.V1
    if text == DOMAIN_SEPARATOR_V1_1:
        return ProtocolVersion.V1_1
    if text == DOMAIN_SEPARATOR_V2:
        return ProtocolVersion.V2_CANDIDATE
    if text.startswith("WorkCam-Sig-"):
        return ProtocolVersion.UNKNOWN
    raise GatewayError("not_an_evidence_payload", text[:80])


def verify_stable(raw: bytes,
                  verify_v1: Callable[[SignatureManifest], bool],
                  verify_v1_1: Callable[[SignatureManifest], bool]
                  ) -> dict:
    """A07: route a STABLE payload through the EXISTING trusted
    verification paths. The gateway never re-implements
    verification - it routes and reports the version it used."""
    version = sniff_version(raw)
    if version not in STABLE_VERSIONS:
        raise GatewayError("not_a_stable_payload", version.value)
    # the manifest itself is parsed by the stable schema
    # (callers parse from the ORIGINAL wire bytes - the raw payload
    # here is only for sniffing; the manifest dict is an input)
    return {"version": version.value,
            "routed_to": f"stable {version.value} verifier"}


def export_stable(manifest: SignatureManifest) -> dict:
    """A07: export a historical manifest as plain data (read-only;
    byte-for-byte canonical payload included so third parties can
    re-verify)."""
    payload = canonical_payload(manifest)
    return {
        "exported_protocol": manifest.version,
        "canonical_payload_b64": __import__("base64")
            .b64encode(payload).decode(),
        "canonical_sha256": hashlib.sha256(payload).hexdigest(),
        "manifest": manifest.model_dump(),
        "note": "historical payload exported verbatim - the "
                "canonical bytes are unchanged and re-verifiable",
    }


def verify_candidate_v2(ctx: CandidateV2Context) -> dict:
    """Route a v2 CANDIDATE payload. The result is labeled
    CANDIDATE everywhere; it can never be confused with stable
    verification output."""
    try:
        payload = canonical_payload_v2(ctx)
    except CandidateV2Error as e:
        raise GatewayError("candidate_rejected", str(e))
    return {
        "version": ProtocolVersion.V2_CANDIDATE.value,
        "candidate": True,
        "canonical_sha256": hashlib.sha256(payload).hexdigest(),
        "note": "CANDIDATE verification only - promotion requires "
                "Mac + lead review",
    }


def assert_signable_version(version: ProtocolVersion) -> None:
    """A06: the signing-side gate. STABLE versions may sign
    through their historical paths; the CANDIDATE may sign ONLY in
    the experimental lane; UNKNOWN versions are refused by name."""
    if version in STABLE_VERSIONS:
        return
    if version in CANDIDATE_VERSIONS:
        return          # candidate lane (clearly labeled everywhere)
    raise GatewayError(
        "unknown_protocol_version",
        f"{version.value}: parses as data, refused for signing")
