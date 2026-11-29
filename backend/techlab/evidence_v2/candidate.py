"""TM-06 A02/A03: evidence protocol CANDIDATE v2 (signature schema
"WorkCam-Sig-v2-CANDIDATE").

THIS IS A CANDIDATE, not a stable protocol. Promotion requires Mac
+ lead review (task-sheet rule). Historical v1/v1.1 payloads are
NEVER modified; v2 only defines what NEW captures MAY sign.

Why v2 (from the executable TM-05 C01 audit):
  1. v1.1 does not sign GPS source or fix time - the C03 freshness
     claim was outside the signature. v2 signs them.
  2. v1.1 location is lat/lon/acc/alt only - a missing location was
     indistinguishable from an unsigned one. v2 signs the MISSING
     REASON (honest absence is part of the claim).
  3. v1.1 signed two device-claimed timestamps but nothing marked
     them as device-claimed IN the payload. v2 adds explicit trust
     labels so a verifier cannot read the payload as truth.
  4. v2 binds the CaptureContext (TM-05 C02/C03): photo id,
     capture session (burst isolation), sample time, trust label,
     location-with-source/fix-time OR missing-reason.

Canonical form discipline (identical to serialization.py):
  - DOMAIN SEPARATOR first line (distinct: never confusable with v1)
  - key=value lines in a FIXED field order
  - floats via the same deterministic formatter (v1.1 grammar)
  - every line newline-separated, no injected newlines in values
"""

from __future__ import annotations

import hashlib
from dataclasses import dataclass

DOMAIN_SEPARATOR_V2 = "WorkCam-Sig-v2-CANDIDATE"

# TM-06 B12: the closed location-source vocabulary (mirrors the
# Swift CaptureLocationSource enum; simulated/external are HONEST
# labels - present in the signed payload, never presented as real
# fixes).
VALID_SOURCES = {
    "core_location_gnss", "core_location_wifi", "manual",
    "simulated", "external_accessory",
}

FIELD_ORDER_V2: list[str] = [
    "protocol",
    "record_id",
    "sequence_number",
    "previous_record_hash",
    "photo_hash",
    # --- the v2 additions (the C01 gaps, now covered) ---
    "capture_session_id",
    "sample_time",
    "sample_time_trust",
    "location_state",        # present | missing
    "latitude",
    "longitude",
    "accuracy_m",
    "altitude_m",
    "location_source",       # NEW: signed source (C01 gap 1)
    "fix_time",              # NEW: signed fix time (C01 gap 1)
    "missing_reason",        # NEW: signed honest absence (gap 2)
    # --- unchanged v1.1 fields, same formats ---
    "capture_timestamp",
    "device_reported_time",
    "device_id",
]


class CandidateV2Error(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


def _format_float(value: float) -> str:
    """Identical grammar to serialization._format_float (v1.1):
    one canonical text per numeric value - the cross-language
    serialization contract (A04/A05) starts from the same rule."""
    if value != value or value in (float("inf"), float("-inf")):
        raise CandidateV2Error("non_finite_float", repr(value))
    if value == int(value) and not (
            value == 0.0 and str(value).startswith("-")):
        return f"{int(value)}.0"
    formatted = f"{value:.10g}"
    if "." not in formatted and "e" not in formatted.lower():
        formatted += ".0"
    return formatted


@dataclass(frozen=True)
class CandidateV2Context:
    """The signed-claim set. Maps 1:1 onto CaptureContext (TM-05
    C02) fields plus the v1.1 chain fields - nothing else enters
    the canonical form."""
    protocol: str                      # "2.0-candidate"
    record_id: str
    sequence_number: int
    previous_record_hash: str | None
    photo_hash: str
    capture_session_id: str
    sample_time: str                    # ISO 8601, device clock
    sample_time_trust: str              # "device_claimed"
    # location: present -> all four + source + fix_time
    location_state: str                 # present | missing
    latitude: float | None
    longitude: float | None
    accuracy_m: float | None
    altitude_m: float | None
    location_source: str | None
    fix_time: str | None
    missing_reason: str | None
    capture_timestamp: str
    device_reported_time: str
    device_id: str

    def validate(self) -> None:
        if self.protocol != "2.0-candidate":
            raise CandidateV2Error("unknown_protocol",
                                    self.protocol)
        if not self.record_id or "\n" in self.record_id:
            raise CandidateV2Error("bad_record_id")
        if self.previous_record_hash is not None and (
                len(self.previous_record_hash) != 64
                or "\n" in self.previous_record_hash):
            raise CandidateV2Error("bad_previous_hash")
        if len(self.photo_hash) != 64:
            raise CandidateV2Error("bad_photo_hash")
        if not self.capture_session_id or \
                "\n" in self.capture_session_id:
            raise CandidateV2Error("bad_capture_session")
        if self.sample_time_trust != "device_claimed":
            raise CandidateV2Error(
                "unsupported_time_trust", self.sample_time_trust)
        if self.location_state == "present":
            if self.latitude is None or self.longitude is None:
                raise CandidateV2Error("present_without_coords")
            import math
            if not (math.isfinite(self.latitude)
                    and math.isfinite(self.longitude)):
                raise CandidateV2Error("non_finite_coordinate")
            if not (-90 <= self.latitude <= 90):
                raise CandidateV2Error("latitude_out_of_range")
            if not (-180 <= self.longitude <= 180):
                raise CandidateV2Error("longitude_out_of_range")
            if self.accuracy_m is not None and not (
                    math.isfinite(self.accuracy_m)):
                raise CandidateV2Error("non_finite_accuracy")
            if self.accuracy_m is not None and self.accuracy_m < 0:
                raise CandidateV2Error("negative_accuracy")
            if self.altitude_m is not None and not (
                    math.isfinite(self.altitude_m)):
                raise CandidateV2Error("non_finite_altitude")
            if not self.location_source:
                raise CandidateV2Error(
                    "present_location_requires_source")   # gap 1
            # TM-06 B12: the source vocabulary is CLOSED and
            # carries the honest simulated/external labels - a v2
            # payload can never sign an invented source string.
            if self.location_source not in VALID_SOURCES:
                raise CandidateV2Error(
                    "unknown_location_source", self.location_source)
            if self.fix_time is None:
                raise CandidateV2Error(
                    "present_location_requires_fix_time")  # gap 1
            if self.missing_reason is not None:
                raise CandidateV2Error(
                    "present_location_with_missing_reason")
        elif self.location_state == "missing":
            if not self.missing_reason:
                raise CandidateV2Error(
                    "missing_location_requires_reason")    # gap 2
            for f in ("latitude", "longitude", "accuracy_m",
                      "altitude_m", "location_source", "fix_time"):
                if getattr(self, f) is not None:
                    raise CandidateV2Error(
                        "missing_location_with_presence_field", f)
        else:
            raise CandidateV2Error("bad_location_state",
                                   self.location_state)


def _line(key: str, value) -> str:
    if value is None:
        return f"{key}=none"
    if isinstance(value, bool):
        raise CandidateV2Error("bool_field", key)
    if isinstance(value, float):
        return f"{key}={_format_float(value)}"
    text = str(value)
    if "\n" in text or "\r" in text:
        raise CandidateV2Error("newline_in_value", key)
    return f"{key}={text}"


def canonical_payload_v2(ctx: CandidateV2Context) -> bytes:
    """The v2 candidate signed bytes. FIXED field order; distinct
    domain separator; same float grammar as v1.1."""
    ctx.validate()
    lines = [DOMAIN_SEPARATOR_V2]
    for field in FIELD_ORDER_V2:
        lines.append(_line(field, getattr(ctx, field)))
    return ("\n".join(lines) + "\n").encode("utf-8")


# ------------------------------------------------- coverage proof

def covered_fields() -> dict:
    """Machine-readable coverage matrix (A08 substrate): every
    FIELD_ORDER_V2 entry is signature-covered, proven by the
    tamper tests. The C01 gap table maps 1:1."""
    return {
        "domain": DOMAIN_SEPARATOR_V2,
        "signed_fields": list(FIELD_ORDER_V2),
        "v2_closes_c01_gaps": {
            "gps_source": "location_source (v1.1: UNSIGNED)",
            "fix_time": "fix_time (v1.1: UNSIGNED)",
            "missing_reason": "missing_reason (v1.1: absent)",
            "time_trust_label": ("sample_time_trust "
                                 "(v1.1: implicit, now explicit)"),
            "burst_isolation": ("capture_session_id "
                                "(v1.1: absent)"),
        },
        "historical_compatibility": ("v1/v1.1 payloads unchanged; "
                                     "v2 signs NEW captures only"),
    }


def tamper_diff(ctx: CandidateV2Context, mutate) -> bool:
    """Coverage oracle for the tamper tests: mutating a
    signature-covered field EITHER changes the canonical bytes
    (legal mutation) OR makes the context fail validation with a
    NAMED refusal (illegal mutation). Both prove the field is
    inside the signed domain; a silently-unchanged payload would
    prove it is NOT covered. Returns True when covered."""
    import dataclasses
    original = canonical_payload_v2(ctx)
    evil = dataclasses.replace(ctx, **mutate)
    try:
        return canonical_payload_v2(evil) != original
    except CandidateV2Error:
        return True        # named refusal = the field is covered
