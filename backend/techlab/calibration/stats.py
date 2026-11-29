"""TM-06 IS18/IS19/IS20/IS21: LiDAR calibration statistics.

The three Apple depth modes are SEPARATE populations:
  raycast            - ARKit raycast single hits
  scene_depth        - ARKit sceneDepth
  smoothed_scene_depth - ARKit sceneDepth smoothed

For each mode independently: bias (mean error vs reference),
repeatability (spread of repeated shots at the same target),
outliers (robust MAD-based, never silently deleted - reported),
RMSE, and a 95% confidence interval on the mean error (normal
approximation, honestly labeled).

NO FABRICATED SENSOR DATA: everything here processes imported
measurement rows (the CSV schema below). The suite uses synthetic
rows with KNOWN injected statistics - proving the MATH, never
claiming any device accuracy. Mac supplies real captures; the
template + report generator emit only what the data shows.
"""

from __future__ import annotations

import csv
import io
import math
from dataclasses import dataclass
from pathlib import Path

MODES = ("raycast", "scene_depth", "smoothed_scene_depth")
CSV_HEADER = [
    "mode", "target_id", "distance_m", "measured_m",
    "material", "lighting", "session_id",
]


class CalibrationError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


@dataclass(frozen=True)
class CalibrationRow:
    mode: str
    target_id: str
    distance_m: float          # the reference (tape/laser) truth
    measured_m: float           # what the device mode reported
    material: str = ""
    lighting: str = ""
    session_id: str = ""

    @property
    def error_m(self) -> float:
        return self.measured_m - self.distance_m


def parse_rows(csv_text: str) -> list[CalibrationRow]:
    """Import the calibration CSV. Strict schema: header exact,
    modes closed vocabulary, values finite, distances positive."""
    reader = csv.DictReader(io.StringIO(csv_text))
    if reader.fieldnames != CSV_HEADER:
        raise CalibrationError(
            "bad_csv_header",
            f"expected {CSV_HEADER}, got {reader.fieldnames}")
    rows: list[CalibrationRow] = []
    seen_headers = False
    for r in reader:
        seen_headers = True
        mode = r["mode"].strip()
        if mode not in MODES:
            raise CalibrationError("unknown_mode", mode)
        try:
            dist = float(r["distance_m"])
            meas = float(r["measured_m"])
        except ValueError as e:
            raise CalibrationError("non_numeric_value", str(e))
        if not (math.isfinite(dist) and math.isfinite(meas)):
            raise CalibrationError("non_finite_value")
        if dist <= 0:
            raise CalibrationError("non_positive_distance",
                                    str(dist))
        rows.append(CalibrationRow(
            mode=mode, target_id=r["target_id"].strip(),
            distance_m=dist, measured_m=meas,
            material=r["material"].strip(),
            lighting=r["lighting"].strip(),
            session_id=r["session_id"].strip()))
    if not seen_headers:
        raise CalibrationError("empty_csv")
    return rows


def _mad(values: list[float]) -> float:
    med = statistics_median(values)
    return statistics_median([abs(v - med) for v in values])


def statistics_median(values: list[float]) -> float:
    s = sorted(values)
    n = len(s)
    if n == 0:
        raise CalibrationError("empty_population")
    if n % 2:
        return s[n // 2]
    return (s[n // 2 - 1] + s[n // 2]) / 2


@dataclass(frozen=True)
class ModeStatistics:
    mode: str
    n: int
    bias_m: float                      # mean error
    rmse_m: float
    repeatability_m: float             # 1-sigma of per-target means
    robust_sigma_m: float               # MAD * 1.4826
    outliers: list[int]                 # indices (>3 robust sigma)
    ci95_half_width_m: float           # t~2 for n>=30; small-n honest
    small_sample_warning: bool

    @property
    def ci95(self) -> tuple[float, float]:
        return (self.bias_m - self.ci95_half_width_m,
                self.bias_m + self.ci95_half_width_m)


def per_target_means(rows: list[CalibrationRow]) -> dict[str, float]:
    by_target: dict[str, list[float]] = {}
    for r in rows:
        by_target.setdefault(r.target_id, []).append(r.error_m)
    return {k: sum(v) / len(v) for k, v in by_target.items()}


def mode_statistics(rows: list[CalibrationRow],
                    mode: str) -> ModeStatistics:
    """Compute the independent-per-mode statistics. Outliers are
    DETECTED and REPORTED (robust 3-sigma rule on errors) - they
    are never silently dropped; the caller decides their policy."""
    sub = [r for r in rows if r.mode == mode]
    if not sub:
        raise CalibrationError("mode_absent", mode)
    errors = [r.error_m for r in sub]
    n = len(errors)

    bias = sum(errors) / n
    rmse = math.sqrt(sum(e * e for e in errors) / n)

    # repeatability: spread of the PER-TARGET mean errors (the
    # mode's consistency across scenes), not the raw spread
    target_means = list(per_target_means(sub).values())
    if len(target_means) > 1:
        mu = sum(target_means) / len(target_means)
        repeatability = math.sqrt(
            sum((t - mu) ** 2 for t in target_means)
            / (len(target_means) - 1))
    else:
        repeatability = 0.0

    # robust sigma + outliers (median/MAD, resistant to the very
    # outliers we are reporting). Degenerate case: MAD == 0 (a
    # large identical bulk) would hide a single wild row from the
    # 3-sigma gate - fall back to honest any-deviation reporting
    # so outliers are never silently absorbed.
    med = statistics_median(errors)
    mad = _mad(errors)
    robust_sigma = 1.4826 * mad
    outliers = []
    if mad > 0:
        outliers = [i for i, e in enumerate(errors)
                   if abs(e - med) > 3 * robust_sigma]
    else:
        outliers = [i for i, e in enumerate(errors)
                   if abs(e - med) > 1e-9]

    # CI on the mean error: normal approx with t2 (honest: the
    # small-sample flag says exactly when this is weak)
    sample_sigma = (math.sqrt(
        sum((e - bias) ** 2 for e in errors) / (n - 1))
        if n > 1 else 0.0)
    ci_half = 2.0 * sample_sigma / math.sqrt(n) if n > 1 else 0.0
    return ModeStatistics(
        mode=mode, n=n, bias_m=bias, rmse_m=rmse,
        repeatability_m=repeatability,
        robust_sigma_m=robust_sigma, outliers=outliers,
        ci95_half_width_m=ci_half,
        small_sample_warning=n < 30)


def analyze(rows: list[CalibrationRow]) -> dict:
    """The full three-mode analysis + the per-condition cutouts
    (material/lighting) the experiment template asks for."""
    out: dict = {"modes": {}, "conditions": {}}
    for mode in MODES:
        try:
            stats = mode_statistics(rows, mode)
            out["modes"][mode] = {
                "n": stats.n,
                "bias_m": round(stats.bias_m, 6),
                "rmse_m": round(stats.rmse_m, 6),
                "repeatability_m": round(stats.repeatability_m, 6),
                "robust_sigma_m": round(stats.robust_sigma_m, 6),
                "outlier_rows": stats.outliers,
                "ci95_m": [round(stats.ci95[0], 6),
                           round(stats.ci95[1], 6)],
                "small_sample_warning": stats.small_sample_warning,
            }
        except CalibrationError:
            out["modes"][mode] = {"absent": True}

    for cond in ("material", "lighting"):
        groups: dict[str, list[CalibrationRow]] = {}
        for r in rows:
            key = getattr(r, cond)
            if key:
                groups.setdefault(key, []).append(r)
        cond_stats = {}
        for key, group in sorted(groups.items()):
            errs = [r.error_m for r in group]
            cond_stats[key] = {
                "n": len(errs),
                "bias_m": round(sum(errs) / len(errs), 6),
            }
        out["conditions"][cond] = cond_stats

    out["honesty"] = (
        "All numbers derive from the IMPORTED rows only. "
        "Synthetic test data proves the math, never a device "
        "accuracy. No cm-level claims are made or implied "
        "without real Mac-captured calibration data.")
    return out


def experiment_template() -> str:
    """The session template Mac fills per device pass (IS21)."""
    return "\n".join([
        ",".join(CSV_HEADER),
        "# mode: one of " + " | ".join(MODES),
        "# distance_m: REFERENCE truth (tape/laser), positive",
        "# measured_m: the device mode's reported distance",
        "# material: e.g. concrete | metal | wood | paint",
        "# lighting: e.g. bright | indoor | low",
        "# session_id: one id per continuous capture session",
        "# AT LEAST 30 rows per mode recommended (small-sample "
        "flag fires below 30)",
        "",
    ])


def render_report(analysis: dict) -> str:
    lines = ["# LiDAR Calibration Report (generated)", ""]
    for mode, s in analysis["modes"].items():
        if s.get("absent"):
            lines.append(f"## {mode}: no data")
            lines.append("")
            continue
        lines.append(f"## {mode}")
        lines.append(f"- n: {s['n']}"
                     + ("  **small sample**"
                        if s["small_sample_warning"] else ""))
        lines.append(f"- bias: {s['bias_m']} m")
        lines.append(f"- RMSE: {s['rmse_m']} m")
        lines.append(f"- repeatability (per-target): "
                      f"{s['repeatability_m']} m")
        lines.append(f"- robust sigma (MAD): "
                      f"{s['robust_sigma_m']} m")
        lines.append(f"- outliers (3 robust-sigma, REPORTED not "
                      f"removed): {s['outlier_rows']}")
        lines.append(f"- mean-error CI95: {s['ci95_m']} m")
        lines.append("")
    for cond, groups in analysis["conditions"].items():
        lines.append(f"## By {cond}")
        for key, s in sorted(groups.items()):
            lines.append(f"- {key}: n={s['n']}, "
                          f"bias={s['bias_m']} m")
        lines.append("")
    lines.append("## Honesty")
    lines.append(analysis["honesty"])
    return "\n".join(lines) + "\n"
