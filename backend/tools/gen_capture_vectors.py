#!/usr/bin/env python
"""TM-05 C03: generate the shared capture-context test vectors.

Deterministic, hand-authored semantic cases (no randomness): every
case pins one contract decision, consumed by BOTH the Python parity
suite and the Swift suite (copied into test resources like the
geometry vectors).
"""

from __future__ import annotations

import json
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
OUT = REPO / "test-vectors" / "capture" / "capture-context-vectors.json"

T0 = 1_760_000_000       # fixed epoch base


def present(lat=40.4128, lon=-3.7038, acc=8.5, fix=T0 - 5,
            shot=T0, source="core_location_gnss", **over):
    ctx = {
        "context_schema": "capture-context/1",
        "photo_id": over.get("photo_id", "ph-vec"),
        "capture_session_id": over.get("session", "sess-vec"),
        "sample_time": shot,
        "sample_time_trust": "device_claimed",
        "location": {
            "kind": "present",
            "latitude": lat, "longitude": lon,
            "accuracy_m": acc, "source": source,
            "fix_time": fix,
        },
        "device_model": None,
    }
    ctx.update({k: v for k, v in over.items()
                if k not in ("photo_id", "session")})
    return ctx


def missing(reason="no_fix_yet", shot=T0, **over):
    ctx = {
        "context_schema": "capture-context/1",
        "photo_id": over.get("photo_id", "ph-vec"),
        "capture_session_id": over.get("session", "sess-vec"),
        "sample_time": shot,
        "sample_time_trust": "device_claimed",
        "location": {"kind": "missing", "reason": reason},
        "device_model": None,
    }
    ctx.update({k: v for k, v in over.items()
                if k not in ("photo_id", "session")})
    return ctx


CASES = []

# --- signing gate (C02) ------------------------------------------
CASES.append({"name": "present_valid_signs",
              "context": present(),
              "expect": {"signing": "ok", "freshness": "fresh"}})
CASES.append({"name": "missing_with_reason_signs",
              "context": missing("permission_denied"),
              "expect": {"signing": "ok",
                         "freshness": "not_applicable"}})
CASES.append({"name": "empty_photo_id_refused",
              "context": present(photo_id=""),
              "expect": {"signing": "refused:empty_photo_id",
                         "freshness": "fresh"}})
CASES.append({"name": "empty_session_id_refused",
              "context": present(session=""),
              "expect": {"signing": "refused:empty_session_id",
                         "freshness": "fresh"}})
CASES.append({"name": "latitude_91_refused",
              "context": present(lat=91.0),
              "expect": {"signing": "refused:latitude_out_of_range",
                         "freshness": "fresh"}})
CASES.append({"name": "longitude_181_refused",
              "context": present(lon=181.0),
              "expect": {"signing": "refused:longitude_out_of_range",
                         "freshness": "fresh"}})
CASES.append({"name": "negative_accuracy_refused",
              "context": present(acc=-3),
              "expect": {"signing": "refused:negative_accuracy",
                         "freshness": "fresh"}})
CASES.append({"name": "unknown_schema_refused_for_signing",
              "context": present(_schema="capture-context/2"),
              "expect": {"signing": "refused:unknown_schema",
                         "freshness": "fresh"}})
CASES.append({"name": "missing_location_without_reason_invalid_wire",
              "context": dict(present(), location={"kind": "missing"}),
              "expect": {"signing": "refused:not_a_capture_context",
                         "freshness": "not_applicable"}})

# --- freshness ladder (C03) --------------------------------------
CASES.append({"name": "fix_5s_old_is_fresh",
              "context": present(fix=T0 - 5),
              "expect": {"signing": "ok", "freshness": "fresh"}})
CASES.append({"name": "fix_exactly_15s_still_fresh",
              "context": present(fix=T0 - 15),
              "expect": {"signing": "ok", "freshness": "fresh"}})
CASES.append({"name": "fix_30s_old_acceptable_30",
              "context": present(fix=T0 - 30),
              "expect": {"signing": "ok",
                         "freshness": "acceptable:30"}})
CASES.append({"name": "fix_3600s_old_stale_3600",
              "context": present(fix=T0 - 3600),
              "expect": {"signing": "ok",
                         "freshness": "stale:3600"}})
CASES.append({"name": "fix_in_future_of_shutter_unknown_age",
              "context": present(fix=T0 + 25),
              "expect": {"signing": "ok",
                         "freshness": "unknown_age"}})
CASES.append({"name": "present_without_fix_time_unknown_age",
              "context": present(fix=None),
              "expect": {"signing": "ok",
                         "freshness": "unknown_age"}})
CASES.append({"name": "manual_source_120s_old_stale_120",
              "context": present(fix=T0 - 120,
                                  source="manual"),
              "expect": {"signing": "ok",
                         "freshness": "stale:120"}})


def main() -> int:
    # apply the _schema override used by the unknown-schema case
    for c in CASES:
        ctx = c["context"]
        if "_schema" in ctx:
            ctx["context_schema"] = ctx.pop("_schema")
    doc = {
        "version": "capture-context-vectors/1.0",
        "wire": "capture-context/1 (JSON, keys are the contract)",
        "notes": "hand-authored semantic cases; consumed by the "
                 "Python parity suite and the Swift suite (copied "
                 "into test resources); deterministic",
        "cases": CASES,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(doc, indent=1) + "\n",
                   encoding="utf-8")
    print(f"vectors -> {OUT} ({len(CASES)} cases)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
