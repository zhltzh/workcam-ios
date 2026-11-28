"""TM-06 B05/B06 tests: clock rollback + forward-jump detection.
Injected values only; zero wall-clock."""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from techlab.time_interval.clock_integrity import (  # noqa: E402
    ClockEventError,
    ClockObservation,
    ClockTracker,
    ClockVerdict,
)


class TestNormalOperation:
    def test_first_observation_is_ok(self):
        t = ClockTracker()
        assert t.observe(ClockObservation(0, 1000.0)) \
            == ClockVerdict.OK
        assert t.wall_contributes

    def test_steady_progression_is_ok(self):
        t = ClockTracker()
        t.observe(ClockObservation(0, 1000.0))
        assert t.observe(ClockObservation(10, 1010.0)) \
            == ClockVerdict.OK
        assert t.observe(ClockObservation(20, 1020.5)) \
            == ClockVerdict.OK

    def test_ntp_micro_step_within_tolerance_is_micro_step(self):
        # sub-tolerance BACKWARD nudge: normal, not an event
        t = ClockTracker(rollback_tolerance_s=2.0)
        t.observe(ClockObservation(0, 1000.0))
        assert t.observe(ClockObservation(10, 999.5)) \
            == ClockVerdict.MICRO_STEP
        assert t.wall_contributes         # still trusted


class TestRollback:
    def test_real_rollback_flags_and_degrades(self):
        t = ClockTracker()
        t.observe(ClockObservation(0, 1000.0))
        t.observe(ClockObservation(100, 1100.0))
        assert t.observe(ClockObservation(200, 1000.0)) \
            == ClockVerdict.ROLLBACK
        assert not t.wall_contributes

    def test_degraded_wall_stays_silent_until_reanchor(self):
        t = ClockTracker()
        t.observe(ClockObservation(0, 1000.0))
        t.observe(ClockObservation(100, 1100.0))
        t.observe(ClockObservation(200, 1000.0))    # rollback
        # later observations (even sane ones) are DEGRADED
        assert t.observe(ClockObservation(300, 1200.0)) \
            == ClockVerdict.DEGRADED
        assert t.observe(ClockObservation(400, 1300.0)) \
            == ClockVerdict.DEGRADED
        assert not t.wall_contributes

    def test_reanchor_restores_trust(self):
        t = ClockTracker()
        t.observe(ClockObservation(0, 1000.0))
        t.observe(ClockObservation(100, 1100.0))
        t.observe(ClockObservation(200, 1000.0))    # rollback
        assert t.reanchor(ClockObservation(200, 1200.0)) \
            == ClockVerdict.OK
        assert t.wall_contributes
        assert t.observe(ClockObservation(210, 1210.0)) \
            == ClockVerdict.OK


class TestForwardJump:
    def test_plausible_sleep_is_ok(self):
        # device slept: mono and wall both advanced ~8h
        t = ClockTracker()
        t.observe(ClockObservation(0, 1000.0))
        assert t.observe(ClockObservation(8 * 3600,
                                          1000 + 8 * 3600)) \
            == ClockVerdict.OK

    def test_implausible_forward_jump_flags(self):
        # mono says 10s passed; wall claims +3 days
        t = ClockTracker()
        t.observe(ClockObservation(0, 1000.0))
        assert t.observe(ClockObservation(10,
                                          1000 + 3 * 86400)) \
            == ClockVerdict.FORWARD_JUMP
        assert not t.wall_contributes

    def test_dst_or_travel_within_bound_stays_ok(self):
        # 1h forward (DST) is inside the 2-day tolerance
        t = ClockTracker()
        t.observe(ClockObservation(0, 1000.0))
        assert t.observe(ClockObservation(600, 1000 + 3600 + 590)) \
            == ClockVerdict.OK


class TestRefusals:
    def test_monotonic_never_goes_backwards(self):
        t = ClockTracker()
        t.observe(ClockObservation(100, 1000.0))
        with pytest.raises(ClockEventError) as ei:
            t.observe(ClockObservation(50, 1050.0))
        assert ei.value.reason == "monotonic_went_backwards"

    @pytest.mark.parametrize("obs", [
        ClockObservation(float("nan"), 1),
        ClockObservation(1, float("inf")),
        ClockObservation(float("-inf"), 1),
    ])
    def test_non_finite_inputs_refused(self, obs):
        with pytest.raises(ClockEventError):
            ClockTracker().observe(obs)

    def test_event_log_records_every_verdict_in_order(self):
        t = ClockTracker()
        t.observe(ClockObservation(0, 1000.0))
        t.observe(ClockObservation(10, 1000.0))
        t.observe(ClockObservation(20, 999.5))      # micro step
        t.observe(ClockObservation(30, 994.0))      # rollback
        t.observe(ClockObservation(40, 999.0))      # degraded
        assert t.events == [ClockVerdict.OK, ClockVerdict.OK,
                            ClockVerdict.MICRO_STEP,
                            ClockVerdict.ROLLBACK,
                            ClockVerdict.DEGRADED]
