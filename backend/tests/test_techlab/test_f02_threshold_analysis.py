"""BREAKTHROUGH-02 F01/F02: the threshold analysis's
cross-language vector suite (the PYTHON leg - the twin of
WallClockThresholdAnalysisTests.swift). Same arithmetic, both
languages; any divergence is a bug in one of them."""
from __future__ import annotations

from techlab.time_uncertainty import (
    wall_threshold_analysis,
    wall_slew_deviation,
)


def test_F01_slew_false_positive_boundary_is_exact():
    row = wall_threshold_analysis(30.0)
    assert row["slew_seconds_to_false_positive"] == 60000.0
    row60 = wall_threshold_analysis(60.0)
    assert row60["slew_seconds_to_false_positive"] == 120000.0


def test_F01_legitimate_mechanisms_never_trip_the_default():
    # a full 12h shift at the max slew rate: 21.6s < 30s
    shift12h = wall_slew_deviation(12 * 3600)
    assert shift12h < 30.0
    # the leap-second SMEAR: 1s spread over 24h = ~11.6ppm of
    # extra rate (NOT the kernel's 500ppm max) - the daily
    # smear deviation is ~1s by definition
    smear_ppm = 1_000_000 / 86_400
    assert wall_slew_deviation(86_400, ppm=smear_ppm) <= 1.0
    # the NTP step bound: far below
    assert wall_threshold_analysis(30.0)[
        "max_step_correction_seconds"] < 30.0


def test_F02_false_negative_bound_is_the_threshold():
    for t in (10.0, 30.0, 60.0, 120.0):
        row = wall_threshold_analysis(t)
        assert row["undetectable_edit_span_seconds"] == t
        assert "UNDETECTABLE" in row["note"]


def test_F02_the_honesty_table_monotone_tradeoff():
    rows = [wall_threshold_analysis(t)
            for t in (10.0, 30.0, 60.0, 120.0)]
    for a, b in zip(rows, rows[1:]):
        assert (a["slew_seconds_to_false_positive"]
                < b["slew_seconds_to_false_positive"])
        assert (a["undetectable_edit_span_seconds"]
                < b["undetectable_edit_span_seconds"])
