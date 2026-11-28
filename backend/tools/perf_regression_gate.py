#!/usr/bin/env python
"""TM-04 G10: repeatable performance-regression gate.

Compares the LATEST soak artifacts (docs/perf/soak-*.json) against
the recorded expectations (backend/tools/perf_baseline.json), with
the F10 honesty rules baked in:

  - WALL-CLOCK deltas are REPORTED, never asserted as absolute
    numbers: the gate compares RELATIVE regression against a
    generous noise envelope, because soak timings vary with host
    load (documented: intermittent background load shifts p50 by
    tens of percent on this desktop).
  - The FUNCTIONAL invariants are HARD gates:
      * errors == 0               (any error fails)
      * monotone resource growth  (a shrink would mean data loss)
      * p50 regression beyond 2.5x the best recorded run fails
        (2.5x absorbs noise; a real regression blows far past it)
      * ops_per_s may not COLLAPSE below half the recorded best
  - DESKTOP numbers only; never iPhone claims (host label enforced
    in artifacts, re-asserted here).

Exit 0 = no regression; 1 = regression (named).
Usage (backend/): python tools/perf_regression_gate.py [--latest N]
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PERF = ROOT.parent / "docs" / "perf"
BASELINE = ROOT / "tools" / "perf_baseline.json"

# soak runs are long; the gate uses the BEST RECORDED comparable
# run as the reference point (best, not average: a regression gate
# must catch "we got slower than we ever were", not "we vary").
P50_REGRESSION_FACTOR = 2.5
OPS_COLLAPSE_FRACTION = 0.5


def load_soaks(latest_n: int) -> list[dict]:
    files = sorted(
        (f for f in PERF.glob("soak-*.json")
         if f.stat().st_size > 0),
        key=lambda f: f.name)          # name = timestamped
    chosen = files[-latest_n:] if latest_n else files
    out = []
    for f in chosen:
        try:
            d = json.loads(f.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        if d.get("mode") != "DESKTOP_SOAK":
            continue
        out.append({"file": f.name, **d})
    return out


def best_run(soaks: list[dict]) -> dict | None:
    """The best recorded FULL-LADDER run: prefer long runs; among
    equal durations prefer the lowest error + fastest p50."""
    if not soaks:
        return None
    full = [s for s in soaks if s.get("duration_s", 0) >= 300]
    pool = full or soaks
    return min(
        pool,
        key=lambda s: (s.get("errors", 1),
                       s.get("iteration_latency_ms", {})
                       .get("p50", 1e9)))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--latest", type=int, default=0,
                    help="only consider the latest N artifacts "
                         "(0 = all)")
    args = ap.parse_args()

    baseline = json.loads(BASELINE.read_text(encoding="utf-8"))
    soaks = load_soaks(args.latest)
    if not soaks:
        print("G10: no soak artifacts found - run the soak ladder "
              "first (nothing fabricated here)")
        return 1
    if not soaks[0].get("host", "").startswith("Windows dev"):
        # host label honesty re-asserted
        print("G10: artifact host label unexpected: "
              f"{soaks[0].get('host')!r}")
        return 1

    best = best_run(soaks)
    latest = soaks[-1]

    failures: list[str] = []
    print(f"{'metric':<28}{'best recorded':>14}"
          f"{'latest run':>14}   verdict")
    print("-" * 72)

    # 1. errors (hard functional gate)
    b_err = best.get("errors", 1)
    l_err = latest.get("errors", 1)
    verdict = "OK" if l_err == 0 else "REGRESSION"
    if l_err != 0:
        failures.append(f"errors: {l_err} (best recorded 0)")
    print(f"{'errors':<28}{b_err:>14}{l_err:>14}   {verdict}")

    # 2. p50 (noise-envelope relative gate)
    b_p50 = best.get("iteration_latency_ms", {}).get("p50", 0.0)
    l_p50 = latest.get("iteration_latency_ms", {}).get("p50", 0.0)
    limit = b_p50 * P50_REGRESSION_FACTOR
    ok = l_p50 <= limit
    if not ok:
        failures.append(
            f"iteration p50 {l_p50}ms > {limit:.1f}ms "
            f"({P50_REGRESSION_FACTOR}x best {b_p50}ms)")
    print(f"{'iteration p50 (ms)':<28}{b_p50:>14.1f}{l_p50:>14.1f}"
          f"   {'OK' if ok else 'REGRESSION'} (limit {limit:.1f})")

    # 3. throughput floor (collapse gate)
    b_ops = best.get("ops_per_s", 0.0)
    l_ops = latest.get("ops_per_s", 0.0)
    floor = b_ops * OPS_COLLAPSE_FRACTION
    ok = l_ops >= floor
    if not ok:
        failures.append(
            f"ops_per_s {l_ops:.2f} collapsed below {floor:.2f} "
            f"(half of best {b_ops:.2f})")
    print(f"{'ops per second':<28}{b_ops:>14.2f}{l_ops:>14.2f}"
          f"   {'OK' if ok else 'REGRESSION'} (floor {floor:.2f})")

    # 4. monotone resource growth (hard functional gate)
    g = latest.get("growth", {})
    first, last = g.get("first", {}), g.get("last", {})
    for key in ("db_bytes", "originals_bytes", "photos",
                "sync_events"):
        f0, l0 = first.get(key), last.get(key)
        if f0 is None or l0 is None:
            continue
        if l0 < f0:
            failures.append(
                f"resource {key} SHRANK during soak: {f0} -> {l0} "
                f"(data-loss signature)")
    mono = not any("SHRANK" in f for f in failures)
    print(f"{'monotone resource growth':<28}{'-':>14}"
          f"{'yes' if mono else 'NO':>14}"
          f"   {'OK' if mono else 'REGRESSION'}")

    # 5. baseline drift report (informative only, never a gate:
    # the soak numbers and the F01/F02/F04/F05 perf-suite numbers
    # are different measurements - comparing them would be noise)
    cand = baseline.get("candidate", {})
    print(f"\nbaseline recorded through {cand.get('measured_through')}"
          f" ({cand.get('branch')}); soak best = "
          f"{best['file']}, latest = {latest['file']}")
    print("DESKTOP observations only - never iPhone claims, "
          "never SLAs (F10).")

    if failures:
        print("\nG10 REGRESSION GATE: FAILED")
        for f in failures:
            print(f"  - {f}")
        return 1
    print("\nG10 REGRESSION GATE: PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
