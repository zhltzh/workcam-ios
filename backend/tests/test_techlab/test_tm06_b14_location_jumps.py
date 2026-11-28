"""TM-06 B14 tests: coordinate jump/speed advisories. Injected
values; physics checked against hand-computed haversines."""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from techlab.time_interval.location_jumps import (  # noqa: E402
    JumpError,
    LocationFix,
    Verdict,
    advise_burst,
    advise_transition,
    haversine_m,
)


def fix(lat: float, lon: float, mono: float) -> LocationFix:
    return LocationFix(latitude=lat, longitude=lon,
                       monotonic_s=mono)


class TestHaversine:
    def test_zero_distance(self):
        assert haversine_m(40.0, -3.0, 40.0, -3.0) == 0.0

    def test_known_city_block(self):
        # Madrid Puerta del Sol -> Plaza de Espana ~1.4km
        d = haversine_m(40.4169, -3.7035, 40.4231, -3.7180)
        assert 1300 < d < 1500, d

    def test_equator_quarter(self):
        # equator 90 degrees apart ~ 10007.5 km quarter meridian
        d = haversine_m(0.0, 0.0, 0.0, 90.0)
        assert 9_900_000 < d < 10_100_000

    def test_refusals(self):
        with pytest.raises(JumpError):
            haversine_m(91, 0, 0, 0)
        with pytest.raises(JumpError):
            haversine_m(0, 181, 0, 0)
        with pytest.raises(JumpError):
            haversine_m(float("nan"), 0, 0, 0)


class TestAdvisories:
    def test_stationary(self):
        v, s = advise_transition(fix(40, -3, 0), fix(40, -3, 30))
        assert v == Verdict.STATIONARY and s == 0.0

    def test_plausible_walk(self):
        # 30m in 60s = 0.5 m/s: a site walk
        v, s = advise_transition(fix(40, -3, 0),
                                  fix(40.00027, -3, 60))
        assert v == Verdict.PLAUSIBLE_WALK
        assert 0.4 < s < 0.6

    def test_plausible_vehicle(self):
        # ~300m in 10s = 30 m/s: driving between sites
        v, s = advise_transition(fix(40, -3, 0),
                                  fix(40.0027, -3, 10))
        assert v == Verdict.PLAUSIBLE_VEHICLE

    def test_implausible_jump(self):
        # ~800m in 2s = 400 m/s: GPS glitch or teleport
        v, s = advise_transition(fix(40, -3, 0),
                                 fix(40.0072, -3, 2))
        assert v == Verdict.JUMP_IMPLAUSIBLE
        assert s > 33.3

    def test_zero_dt_is_unknown_never_guessed(self):
        v, s = advise_transition(fix(40, -3, 5), fix(40.001, -3, 5))
        assert v == Verdict.UNKNOWN
        assert s is None

    def test_thresholds_inverted_refused(self):
        with pytest.raises(JumpError):
            advise_transition(fix(40, -3, 0), fix(40, -3, 1),
                              max_walking_mps=10.0,
                              max_vehicle_mps=1.0)

    def test_monotonic_enforced(self):
        with pytest.raises(JumpError):
            advise_transition(fix(40, -3, 10), fix(40, -3, 5))


class TestBurst:
    def test_burst_pairs_judged_independently(self):
        verdicts = advise_burst([
            fix(40, -3, 0),
            fix(40.00027, -3, 60),      # walk
            fix(40.0072, -3, 62),       # jump
            fix(40.0072, -3, 90),       # stationary after
        ])
        assert [v for v, _ in verdicts] == [
            Verdict.PLAUSIBLE_WALK,
            Verdict.JUMP_IMPLAUSIBLE,
            Verdict.STATIONARY,
        ]

    def test_empty_and_single_burst(self):
        assert advise_burst([]) == []
        assert advise_burst([fix(40, -3, 0)]) == []
