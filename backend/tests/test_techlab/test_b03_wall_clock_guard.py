"""BREAKTHROUGH-01 B03/B10: the wall-clock guard's cross-language
vector suite - the PYTHON leg. The same vectors run against
WorkCamTime/WallClockGuard.swift (WallClockGuardTests.swift);
any verdict difference between the two languages is a bug in one
of them. The shared vectors live in BOTH files verbatim."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone

from techlab.time_uncertainty import check_wall_clock

UTC = timezone.utc
T0 = datetime(2026, 12, 1, 12, 0, 0, tzinfo=UTC)

# the shared vector table (mirror in WallClockGuardTests.swift):
# (label, anchor_wall_offset_s, delta_mono_s, wall_deviation_s,
#  boot_change, expected_kind)
VECTORS = [
    ("consistent_zero_dev", 0.0, 10.0, 0.0, False, "consistent"),
    ("consistent_ntp_microstep", 0.0, 3600.0, -2.5, False,
     "consistent"),
    ("consistent_at_threshold", 0.0, 60.0, 30.0, False,
     "consistent"),
    ("back_jump_one_hour", 0.0, 3600.0, -3600.0, False,
     "back_jump"),
    ("forward_jump_two_hours", 0.0, 60.0, 7200.0, False,
     "forward_jump"),
    ("back_jump_just_over", 0.0, 60.0, -30.5, False, "back_jump"),
    ("reboot_breaks_chain", 0.0, 999.0, 0.0, True, "chain_broken"),
]


def test_b03_wall_guard_vectors():
    for (label, _, delta_mono, wall_dev, boot_change,
         expected) in VECTORS:
        anchor_wall = T0
        sample_wall = T0 + timedelta(
            seconds=delta_mono + wall_dev)
        anchor_boot = "boot-A"
        sample_boot = "boot-B" if boot_change else "boot-A"
        kind, dev, evidence, limitation = check_wall_clock(
            anchor_wall, 100.0, anchor_boot,
            sample_wall, 100.0 + delta_mono, sample_boot)
        assert kind == expected, (
            f"{label}: expected {expected}, got {kind} "
            f"({evidence})")
        # the deviation is signed: back jumps negative, forward
        # positive (chain_broken has no deviation)
        if kind == "back_jump":
            assert dev < 0
        if kind == "forward_jump":
            assert dev > 0
        # every verdict carries the limitation note (B's red
        # line: no absolute-trust claims anywhere)
        assert limitation


def test_b03_consistency_is_not_clean_bill():
    """The red line: a consistent verdict never claims the clock
    was untouched - the limitation text says so."""
    _, _, _, limitation = check_wall_clock(
        T0, 0.0, "boot-A", T0 + timedelta(seconds=5),
        5.0, "boot-A")
    assert "NOT evidence" in limitation or "not" in limitation.lower()
