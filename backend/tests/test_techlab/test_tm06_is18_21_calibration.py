"""TM-06 IS18-21 tests: LiDAR calibration statistics. SYNTHETIC
rows with KNOWN injected statistics - the suite proves the MATH;
no device accuracy is claimed or implied anywhere."""

from __future__ import annotations

import math
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from techlab.calibration import (  # noqa: E402
    CalibrationError,
    CalibrationRow,
    MODES,
    analyze,
    experiment_template,
    mode_statistics,
    parse_rows,
    render_report,
)


def row(mode="raycast", target="t1", dist=5.0, meas=None,
        material="concrete", lighting="bright",
        session_id="s1") -> CalibrationRow:
    return CalibrationRow(mode=mode, target_id=target,
                          distance_m=dist,
                          measured_m=(meas if meas is not None
                                      else dist + 0.01),
                          material=material, lighting=lighting,
                          session_id=session_id)


def csv_lines(rows: list[CalibrationRow]) -> str:
    import io
    out = io.StringIO()
    out.write("mode,target_id,distance_m,measured_m,material,"
              "lighting,session_id\n")
    for r in rows:
        out.write(f"{r.mode},{r.target_id},{r.distance_m},"
                  f"{r.measured_m},{r.material},{r.lighting},"
                  f"{r.session_id}\n")
    return out.getvalue()


class TestImport:
    def test_roundtrip_preserves_every_field(self):
        text = csv_lines([row(meas=5.03), row(mode="scene_depth",
                                             target="t2",
                                             meas=5.10)])
        parsed = parse_rows(text)
        assert parsed[0].measured_m == 5.03
        assert parsed[1].mode == "scene_depth"
        assert parsed[1].error_m == pytest.approx(0.10)

    def test_bad_header_named_refusal(self):
        with pytest.raises(CalibrationError) as ei:
            parse_rows("wrong,header\nx,y\n")
        assert ei.value.reason == "bad_csv_header"

    def test_unknown_mode_named_refusal(self):
        bad = csv_lines([row()]).replace("raycast", "voodoo")
        with pytest.raises(CalibrationError) as ei:
            parse_rows(bad)
        assert ei.value.reason == "unknown_mode"

    def test_non_positive_distance_refused(self):
        with pytest.raises(CalibrationError):
            parse_rows(csv_lines([row(dist=-1)]))

    def test_mode_vocabulary_is_closed(self):
        assert MODES == ("raycast", "scene_depth",
                         "smoothed_scene_depth")

    def test_template_is_the_schema(self):
        t = experiment_template()
        assert "mode,target_id,distance_m,measured_m" in t
        assert "raycast" in t


class TestMath:
    def test_bias_recovers_an_injected_offset(self):
        rows = [row(meas=5.0 + 0.05) for _ in range(40)]
        rows += [row(target="t2", meas=8.0 + 0.05)
                 for _ in range(40)]
        # distance differs per target; fix distances properly:
        rows = ([CalibrationRow("raycast", "t1", 5.0, 5.05,
                                session_id="s1")
                 for _ in range(40)]
                + [CalibrationRow("raycast", "t2", 8.0, 8.05,
                                  session_id="s1")
                   for _ in range(40)])
        stats = mode_statistics(rows, "raycast")
        assert stats.bias_m == pytest.approx(0.05, abs=1e-9)
        assert stats.rmse_m == pytest.approx(0.05, abs=1e-9)
        # identical errors per target -> zero repeatability spread
        assert stats.repeatability_m == pytest.approx(0.0)
        assert not stats.small_sample_warning

    def test_rmse_matches_hand_computation(self):
        errors = [0.0, 0.1, -0.1, 0.2]
        rows = [CalibrationRow("raycast", f"t{i}", 5.0,
                               5.0 + e) for i, e in
                enumerate(errors)]
        stats = mode_statistics(rows, "raycast")
        expected = math.sqrt(sum(e * e for e in errors)
                             / len(errors))
        assert stats.rmse_m == pytest.approx(expected)
        assert stats.small_sample_warning      # 4 rows

    def test_outliers_detected_reported_never_dropped(self):
        rows = [CalibrationRow("raycast", f"t{i}", 5.0, 5.0
                               + (0.01 if i < 30 else 2.0))
                for i in range(33)]
        stats = mode_statistics(rows, "raycast")
        # the three wild rows are REPORTED as indices
        assert stats.outliers == [30, 31, 32]
        # and the robust sigma resisted them (median/MAD)
        assert stats.robust_sigma_m == 0.0  # MAD degenerate: bulk identical (honest sigma)

    def test_repeatability_is_per_target_consistency(self):
        # three targets, each shot 10x; per-target biases differ
        # by 0.02 -> the repeatability tracks that spread
        rows = []
        for t, bias in (("t1", 0.01), ("t2", 0.03),
                        ("t3", 0.05)):
            rows += [CalibrationRow("scene_depth", t, 5.0,
                                    5.0 + bias)
                     for _ in range(10)]
        stats = mode_statistics(rows, "scene_depth")
        # spread of {0.01, 0.03, 0.05} -> stddev = 0.02
        assert stats.repeatability_m == pytest.approx(0.02,
                                                        abs=1e-9)

    def test_empty_mode_named_refusal(self):
        with pytest.raises(CalibrationError) as ei:
            mode_statistics([row()], "scene_depth")
        assert ei.value.reason == "mode_absent"


class TestAnalysisAndReport:
    def full_rows(self):
        rows = []
        for i, mode in enumerate(MODES):
            for j in range(40):
                rows.append(CalibrationRow(
                    mode, f"t{j % 8}", 3.0 + j * 0.1,
                    3.0 + j * 0.1 + 0.02 + i * 0.005,
                    material=["concrete", "metal"][j % 2],
                    lighting=["bright", "low"][j % 3 % 2]))
        return rows

    def test_three_modes_analyzed_independently(self):
        a = analyze(self.full_rows())
        for mode in MODES:
            s = a["modes"][mode]
            assert s["n"] == 40
            assert not s["small_sample_warning"]
            assert "absent" not in s
        # the injected biases differ per mode and come back
        assert a["modes"]["raycast"]["bias_m"] == \
            pytest.approx(0.02, abs=1e-6)
        assert a["modes"]["smoothed_scene_depth"]["bias_m"] == \
            pytest.approx(0.02 + 2 * 0.005, abs=1e-6)

    def test_condition_cutouts_by_material_and_lighting(self):
        a = analyze(self.full_rows())
        assert set(a["conditions"]["material"]) == \
            {"concrete", "metal"}
        assert set(a["conditions"]["lighting"]) == \
            {"bright", "low"}

    def test_report_renders_honesty_and_numbers(self):
        a = analyze(self.full_rows())
        text = render_report(a)
        assert "## raycast" in text
        assert "small sample" not in text     # 40 rows each
        assert "Honesty" in text
        assert "never a device accuracy" in a["honesty"]
        assert "No cm-level claims" in a["honesty"]

    def test_absent_mode_rendered_honestly(self):
        rows = [row() for _ in range(40)]
        text = render_report(analyze(rows))
        assert "no data" in text      # the other two modes absent
