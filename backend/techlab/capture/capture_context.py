"""TM-05 C02/C03: CaptureContext reference implementation + the
location-snapshot freshness policy - the Python mirror of
swift/WorkCamCore/Sources/WorkCamModels/CaptureContext.swift and
LocationSnapshot.swift.

Both languages consume the SAME wire format and the SAME test
vectors (test-vectors/capture/capture-context-vectors.json), so the
contract cannot drift. This is the data model Mac KEY-03 binds into
the evidence protocol.

Honesty rules (structural):
  - device-claimed time only; no "taken at" claims
  - missing location is first-class WITH a reason
  - freshness is ADVISORY: it never deletes or downgrades anything
  - unknown schema versions parse but are refused for signing
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

SCHEMA_V1 = "capture-context/1"
KNOWN_SCHEMAS = {SCHEMA_V1}

FRESH_MAX_AGE_S = 15.0
ACCEPTABLE_MAX_AGE_S = 60.0

REPO = Path(__file__).resolve().parents[3]
VECTORS = REPO / "test-vectors" / "capture" / \
    "capture-context-vectors.json"


class CaptureContextError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


# ------------------------------------------------------------- decode

def decode(data: bytes | str) -> dict:
    """Parse the wire JSON. Returns the raw dict (data is data)."""
    if isinstance(data, bytes):
        data = data.decode("utf-8")
    obj = json.loads(data)
    if not isinstance(obj, dict) or "context_schema" not in obj:
        raise CaptureContextError("not_a_capture_context")
    return obj


def schema_of(context: dict) -> str:
    return context["context_schema"]


def is_signable_schema(context: dict) -> bool:
    return schema_of(context) in KNOWN_SCHEMAS


# ------------------------------------------------------ signing gate

VALID_SOURCES = {
    "core_location_gnss", "core_location_wifi", "manual",
    # TM-06 B12: simulated/external sources are honest labels -
    # they must never be presented as real fixes.
    "simulated", "external_accessory",
}

VALID_MISSING_REASONS = {
    "permission_denied", "services_off", "no_fix_yet",
    "user_declined_for_privacy",
}


def validate_for_signing(context: dict) -> None:
    """Structural gate (the Swift twin throws the same names)."""
    if not is_signable_schema(context):
        raise CaptureContextError(
            "unknown_schema", schema_of(context))
    if not context.get("photo_id"):
        raise CaptureContextError("empty_photo_id")
    if not context.get("capture_session_id"):
        raise CaptureContextError("empty_session_id")
    loc = context.get("location") or {}
    if loc.get("kind") == "missing":
        # a missing location MUST carry a valid reason (the Swift
        # decode layer enforces the same by failing to decode an
        # unknown reason value)
        if loc.get("reason") not in VALID_MISSING_REASONS:
            raise CaptureContextError("not_a_capture_context",
                                      "missing without reason")
        return
    if loc.get("kind") != "present":
        raise CaptureContextError("not_a_capture_context",
                                  str(loc.get("kind")))
    lat = loc.get("latitude")
    lon = loc.get("longitude")
    if lat is None or lon is None:
        raise CaptureContextError("non_finite_coordinate")
    if not (isinstance(lat, (int, float)) and lat == lat
            and abs(lat) != float("inf")):
        raise CaptureContextError("non_finite_coordinate")
    if not (isinstance(lon, (int, float)) and lon == lon
            and abs(lon) != float("inf")):
        raise CaptureContextError("non_finite_coordinate")
    if abs(lat) > 90:
        raise CaptureContextError("latitude_out_of_range",
                                  str(lat))
    if abs(lon) > 180:
        raise CaptureContextError("longitude_out_of_range",
                                  str(lon))
    acc = loc.get("accuracy_m")
    if acc is not None:
        if not isinstance(acc, (int, float)) or acc != acc \
                or acc == float("inf") or acc < 0:
            raise CaptureContextError("negative_accuracy",
                                      str(acc))
    # TM-06 B12 (the gap the first test run caught): the source
    # vocabulary was DEFINED here but never CHECKED on this side -
    # only v2 enforced it. A present location must carry a source
    # from the CLOSED vocabulary (simulated/external are honest
    # members; invented strings are refused by name).
    source = loc.get("source")
    if source not in VALID_SOURCES:
        raise CaptureContextError(
            "unknown_location_source", str(source))


# ------------------------------------------------- freshness (C03)

def evaluate_snapshot(context: dict) -> str:
    """Verdict string, identical vocabulary to the Swift side:
    fresh | acceptable:<age> | stale:<age> | unknown_age |
    not_applicable
    """
    loc = context.get("location") or {}
    if loc.get("kind") == "missing":
        return "not_applicable"
    fix_time = loc.get("fix_time")
    if fix_time is None:
        return "unknown_age"
    age = context["sample_time"] - fix_time
    if age < 0:
        return "unknown_age"        # clocked after the shutter
    if age <= FRESH_MAX_AGE_S:
        return "fresh"
    if age <= ACCEPTABLE_MAX_AGE_S:
        return f"acceptable:{age:g}"
    return f"stale:{age:g}"


def burst_verdicts(contexts: list[dict]) -> list[str]:
    return [evaluate_snapshot(c) for c in contexts]


def run_vectors() -> list[tuple[str, dict, dict]]:
    v = json.loads(VECTORS.read_text(encoding="utf-8"))
    return [(c["name"], c["context"], c["expect"])
            for c in v["cases"]]
