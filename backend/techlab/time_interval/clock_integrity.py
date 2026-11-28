"""TM-06 B05/B06: system clock rollback + large forward-jump
detection.

The discipline: device wall-clock is DATA, monotonic clock is the
lattice. Every wall reading is compared against the monotonic
lattice; a wall reading that moved BACKWARD past tolerance, or
forward past plausibility, is flagged and the honest state is
'anchor only' (the wall clock stops contributing to any time claim
until re-anchored).

Thresholds are configurable + justified:
  ROLLBACK_TOLERANCE_S   = 2.0   (NTP micro-steps are normal;
                                  anything larger is a real event)
  FORWARD_JUMP_TOLERANCE_S = 86400*2  (a 2-day wall jump without a
                                  matching monotonic span cannot be
                                  a sleep; battery death? flagged)
The detector NEVER adjusts any clock - it only reports named
verdicts (advisory discipline, like C03 freshness).
"""

from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum


class ClockEventError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


class ClockVerdict(str, Enum):
    OK = "ok"
    MICRO_STEP = "micro_step"            # within tolerance: normal
    ROLLBACK = "rollback"                # wall went backward
    FORWARD_JUMP = "forward_jump"        # wall jumped implausibly
    DEGRADED = "degraded"                # previously flagged: wall
                                          # contributes nothing now


ROLLBACK_TOLERANCE_S = 2.0
FORWARD_JUMP_TOLERANCE_S = 2 * 86400.0


@dataclass(frozen=True)
class ClockObservation:
    """One (monotonic, wall) pair. Monotonic must be strictly
    non-decreasing across a session (caller enforces via the
    tracker); wall is what the OS says (untrusted data)."""
    monotonic_s: float
    wall_s: float


@dataclass
class ClockTracker:
    """Session-scoped state comparing wall readings against the
    monotonic lattice. Restart => a NEW tracker (B04: the old
    monotonic mapping is invalidated by construction)."""
    rollback_tolerance_s: float = ROLLBACK_TOLERANCE_S
    forward_jump_tolerance_s: float = FORWARD_JUMP_TOLERANCE_S

    last: ClockObservation | None = None
    degraded: bool = False
    events: list[ClockVerdict] = field(default_factory=list)

    def observe(self, observation: ClockObservation) -> ClockVerdict:
        if observation.monotonic_s != observation.monotonic_s or \
                observation.monotonic_s in (float("inf"),
                                           float("-inf")):
            raise ClockEventError("non_finite_monotonic")
        if observation.wall_s != observation.wall_s or \
                observation.wall_s in (float("inf"),
                                       float("-inf")):
            raise ClockEventError("non_finite_wall")

        if self.degraded:
            # B05/B06 rule: once flagged, the wall clock is
            # SILENT. It re-enters only via an explicit re-anchor
            # (reanchor()); observations before that stay DEGRADED.
            self.events.append(ClockVerdict.DEGRADED)
            return ClockVerdict.DEGRADED

        if self.last is None:
            self.last = observation
            self.events.append(ClockVerdict.OK)
            return ClockVerdict.OK

        if observation.monotonic_s < self.last.monotonic_s:
            raise ClockEventError(
                "monotonic_went_backwards",
                f"{observation.monotonic_s} < "
                f"{self.last.monotonic_s}")

        mono_delta = observation.monotonic_s \
            - self.last.monotonic_s
        wall_delta = observation.wall_s - self.last.wall_s

        if wall_delta < -self.rollback_tolerance_s:
            # B05: real rollback (beyond NTP micro-step noise)
            self.degraded = True
            self.events.append(ClockVerdict.ROLLBACK)
            return ClockVerdict.ROLLBACK

        if wall_delta > mono_delta + self.forward_jump_tolerance_s:
            # B06: the wall advanced more than the monotonic span
            # could plausibly explain (tolerance covers e.g. DST or
            # genuine travel only up to the bound)
            self.degraded = True
            self.events.append(ClockVerdict.FORWARD_JUMP)
            return ClockVerdict.FORWARD_JUMP

        verdict = (ClockVerdict.MICRO_STEP
                   if wall_delta < 0 else ClockVerdict.OK)
        self.last = observation
        self.events.append(verdict)
        return verdict

    def reanchor(self, observation: ClockObservation) -> ClockVerdict:
        """Explicit re-anchor after a server exchange validated the
        wall clock (B01/B02 provide the interval). Only this call
        clears DEGRADED."""
        self.degraded = False
        self.last = observation
        self.events.append(ClockVerdict.OK)
        return ClockVerdict.OK

    @property
    def wall_contributes(self) -> bool:
        """The single gate consumers use: is the wall clock allowed
        to contribute to time claims right now?"""
        return not self.degraded
