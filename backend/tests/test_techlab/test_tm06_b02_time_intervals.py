"""TM-06 B02 tests: RTT + time-uncertainty intervals. Pure math,
injected clocks, zero wall-clock."""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from techlab.time_interval import (  # noqa: E402
    AnchoredInterval,
    ExchangeTimes,
    IntervalError,
    compute_interval,
    offline_interval,
)


class TestIntervalComputation:
    def test_zero_delay_exchange_gives_point_width_zero(self):
        # t0=t1=t2=t3: perfect symmetric exchange
        iv = compute_interval(ExchangeTimes(100.0, 100.0, 100.0,
                                            100.0))
        assert iv.rtt == 0
        assert iv.width == 0
        assert iv.low == 100.0
        assert iv.contains(100.0)

    def test_symmetric_rtt_widens_the_interval_symmetrically(self):
        # client sends at 0, server sees 5..7 (2s processing),
        # client receives at 10 -> rtt = 8
        iv = compute_interval(ExchangeTimes(0.0, 5.0, 7.0, 10.0))
        assert iv.rtt == 8.0
        assert iv.low == pytest.approx(2.0)     # 6 - 4
        assert iv.high == pytest.approx(10.0)   # 6 + 4
        assert iv.width == 8.0

    def test_asymmetry_allowance_only_widens_never_shrinks(self):
        base = compute_interval(ExchangeTimes(0, 5, 7, 10))
        wider = compute_interval(ExchangeTimes(0, 5, 7, 10),
                                 max_asymmetry=4.0)
        assert wider.width == base.width + 4.0
        assert wider.low < base.low and wider.high > base.high

    def test_interval_contains_the_server_midpoint(self):
        iv = compute_interval(ExchangeTimes(0, 5, 7, 10))
        assert iv.contains(6.0)          # server mid

    def test_receipt_field_is_an_interval_never_a_point(self):
        iv = compute_interval(ExchangeTimes(0, 5, 7, 10))
        field = iv.as_receipt_field()
        assert field.startswith("[") and "," in field
        assert iv.method in field

    def test_high_rtt_means_wide_honest_interval(self):
        slow = compute_interval(ExchangeTimes(0, 50, 52, 100))
        fast = compute_interval(ExchangeTimes(0, 5, 7, 10))
        assert slow.width > fast.width


class TestRefusals:
    def test_negative_rtt_refused_by_name(self):
        # impossible asymmetry: client observed a 5s window while
        # the server sat on the request 10s -> rtt = -5
        with pytest.raises(IntervalError) as ei:
            compute_interval(ExchangeTimes(0, 0, 10, 5))
        assert ei.value.reason == "negative_rtt_asymmetry"

    def test_client_clock_monotonicity_enforced(self):
        with pytest.raises(IntervalError) as ei:
            compute_interval(ExchangeTimes(10, 0, 1, 5))
        assert ei.value.reason == "client_clock_non_monotonic"

    def test_server_clock_monotonicity_enforced(self):
        with pytest.raises(IntervalError) as ei:
            compute_interval(ExchangeTimes(0, 7, 6, 10))
        assert ei.value.reason == "server_clock_non_monotonic"

    def test_negative_asymmetry_drift_refused(self):
        with pytest.raises(IntervalError):
            compute_interval(ExchangeTimes(0, 5, 7, 10),
                             max_asymmetry=-1)
        with pytest.raises(IntervalError):
            offline_interval(None,
                             AnchoredInterval(0, 1, 0.5),
                             drift_bound_per_second=-0.1)


class TestOfflineWidening:
    def test_no_anchor_no_exchange_is_unverified(self):
        with pytest.raises(IntervalError) as ei:
            offline_interval(None, None, 0.05)
        assert ei.value.reason == "no_time_evidence"

    def test_exchange_without_anchor_is_unverified_infinite(self):
        iv = offline_interval(ExchangeTimes(0, 5, 7, 10), None,
                              0.05)
        assert iv.method == "unverified"
        assert iv.low == float("-inf")
        assert iv.high == float("inf")

    def test_anchor_grown_by_drift_over_offline_elapsed(self):
        anchor = AnchoredInterval(99.5, 100.5, 1.0)
        # offline window the client can prove: 200 seconds
        grown = offline_interval(
            ExchangeTimes(0, 0, 0, 200), anchor,
            drift_bound_per_second=0.05)      # 50 ppm
        assert grown.method == "anchored+drift"
        assert grown.low == pytest.approx(99.5 - 10.0)
        assert grown.high == pytest.approx(100.5 + 10.0)

    def test_zero_elapsed_keeps_the_anchor_width(self):
        anchor = AnchoredInterval(99.5, 100.5, 1.0)
        same = offline_interval(ExchangeTimes(0, 0, 0, 0),
                                anchor, 0.05)
        assert same.low == anchor.low
        assert same.high == anchor.high

    def test_anchor_alone_passes_through_unchanged(self):
        anchor = AnchoredInterval(10, 12, 0.5)
        out = offline_interval(None, anchor, 0.05)
        assert out == anchor

    def test_drift_widening_is_monotone_in_elapsed(self):
        anchor = AnchoredInterval(0, 1, 0.5)
        shorter = offline_interval(ExchangeTimes(0, 0, 0, 10),
                                   anchor, 0.05)
        longer = offline_interval(ExchangeTimes(0, 0, 0, 100),
                                 anchor, 0.05)
        assert longer.width > shorter.width
        assert shorter.width >= anchor.width
