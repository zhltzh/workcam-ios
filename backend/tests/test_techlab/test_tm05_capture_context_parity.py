"""TM-05 C02/C03 parity tests: the shared capture-context vectors
must produce identical verdicts in Python and Swift (the Swift suite
consumes the same file). Contract cannot drift."""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from techlab.capture import (  # noqa: E402
    CaptureContextError,
    evaluate_snapshot,
    run_vectors,
    validate_for_signing,
    SCHEMA_V1,
)


class TestSigningGate:
    def test_present_valid_context_signs(self):
        for name, ctx, expect in run_vectors():
            if name != "present_valid_signs":
                continue
            validate_for_signing(ctx)
            assert expect["signing"] == "ok"

    def test_every_refusal_name_matches_the_vectors(self):
        seen = []
        for name, ctx, expect in run_vectors():
            if not expect["signing"].startswith("refused:"):
                validate_for_signing(ctx)   # must not raise
                continue
            expected_name = expect["signing"].split(":", 1)[1]
            with pytest.raises(CaptureContextError) as ei:
                validate_for_signing(ctx)
            assert ei.value.reason == expected_name, (
                f"{name}: expected {expected_name}, "
                f"got {ei.value.reason}")
            seen.append(name)
        # the refusal matrix is populated, not vacuous
        assert len(seen) >= 6

    def test_unknown_schema_parses_but_never_signs(self):
        import json
        future = json.dumps({
            "context_schema": "capture-context/9",
            "photo_id": "x", "capture_session_id": "s",
            "sample_time": 0, "sample_time_trust": "device_claimed",
            "location": {"kind": "missing",
                         "reason": "no_fix_yet"},
        })
        # decode succeeds (data is data)
        from techlab.capture import decode, schema_of
        obj = decode(future)
        assert schema_of(obj) == "capture-context/9"
        # signing refuses
        with pytest.raises(CaptureContextError) as ei:
            validate_for_signing(obj)
        assert ei.value.reason == "unknown_schema"
        assert SCHEMA_V1 == "capture-context/1"


class TestFreshness:
    def test_verdict_vocabulary_matches_the_vectors(self):
        checked = 0
        for name, ctx, expect in run_vectors():
            got = evaluate_snapshot(ctx)
            assert got == expect["freshness"], (
                f"{name}: expected {expect['freshness']}, got {got}")
            checked += 1
        assert checked >= 16

    def test_freshness_thresholds_are_pinned(self):
        import json
        base = run_vectors()[0][1]        # present_valid_signs ctx

        def ctx_with_fix_delta(delta):
            c = json.loads(json.dumps(base))
            c["location"]["fix_time"] = base["sample_time"] - delta
            return c

        assert evaluate_snapshot(ctx_with_fix_delta(0)) == "fresh"
        assert evaluate_snapshot(ctx_with_fix_delta(15)) == "fresh"
        assert evaluate_snapshot(
            ctx_with_fix_delta(15.1)) == "acceptable:15.1"
        assert evaluate_snapshot(ctx_with_fix_delta(60)) == \
            "acceptable:60"
        assert evaluate_snapshot(ctx_with_fix_delta(60.1)) == \
            "stale:60.1"

    def test_future_fix_time_is_unknown_age_never_negative(self):
        import json
        base = run_vectors()[0][1]
        c = json.loads(json.dumps(base))
        c["location"]["fix_time"] = base["sample_time"] + 30
        assert evaluate_snapshot(c) == "unknown_age"


class TestBurstIsolation:
    def test_burst_sequence_ages_monotonically(self):
        import json
        base = run_vectors()[0][1]
        shot = base["sample_time"]
        fix = shot - 10
        contexts = []
        for i in range(4):
            c = json.loads(json.dumps(base))
            c["photo_id"] = f"burst-{i}"
            c["sample_time"] = shot + i * 30     # 0s,30s,60s,90s
            c["location"]["fix_time"] = fix     # SAME reused fix
            contexts.append(c)
        verdicts = [v.split(":")[0] for v in
                    (evaluate_snapshot(c) for c in contexts)]
        # ages: 10s, 40s, 70s, 100s against the SAME fix -
        # fresh -> acceptable -> stale -> stale, never improving
        assert verdicts == ["fresh", "acceptable", "stale",
                           "stale"]
