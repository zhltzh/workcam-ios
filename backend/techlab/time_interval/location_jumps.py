"""TM-06 B14: coordinate jump / speed quality advisories.

Given consecutive location snapshots, report PLAUSIBILITY
advisories - never proof, never deletion, never a downgrade of the
stored data. The verdicts feed the same honest-labeling UI as C03
freshness.

Physics thresholds (configurable + justified):
  MAX_WALKING_MPS   = 1.4    (brisk walk; site work is slower)
  MAX_VEHICLE_MPS   = 33.3   (~120 km/h; anything faster is not a
                              photo walk)
Speed is computed from HAVERSINE ground distance / mono delta - a
missing fix time makes speed UNKNOWABLE (never guessed).
"""

from __future__ import annotations

import math
from dataclasses import dataclass

EARTH_RADIUS_M = 6_371_008.8
MAX_WALKING_MPS = 1.4
MAX_VEHICLE_MPS = 33.3


class JumpError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


def haversine_m(lat1: float, lon1: float,
                lat2: float, lon2: float) -> float:
    """Ground distance in meters (validated inputs)."""
    for v in (lat1, lon1, lat2, lon2):
        if v != v or v in (float("inf"), float("-inf")):
            raise JumpError("non_finite_coordinate", repr(v))
    if not (-90 <= lat1 <= 90 and -90 <= lat2 <= 90):
        raise JumpError("latitude_out_of_range")
    if not (-180 <= lon1 <= 180 and -180 <= lon2 <= 180):
        raise JumpError("longitude_out_of_range")
    p1 = math.radians(lat1)
    p2 = math.radians(lat2)
    dp = p2 - p1
    dl = math.radians(lon2 - lon1)
    a = (math.sin(dp / 2) ** 2
         + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2)
    return 2 * EARTH_RADIUS_M * math.asin(math.sqrt(a))


class Verdict:
    STATIONARY = "stationary"
    PLAUSIBLE_WALK = "plausible_walk"
    PLAUSIBLE_VEHICLE = "plausible_vehicle"
    JUMP_IMPLAUSIBLE = "jump_implausible"
    UNKNOWN = "unknown_speed"          # missing fix time / zero dt


@dataclass(frozen=True)
class LocationFix:
    latitude: float
    longitude: float
    monotonic_s: float                 # the lattice (B05/B06)


def advise_transition(prev: LocationFix, nxt: LocationFix,
                      max_walking_mps: float = MAX_WALKING_MPS,
                      max_vehicle_mps: float = MAX_VEHICLE_MPS
                      ) -> tuple[str, float | None]:
    """(verdict, speed_mps). ADVISORY ONLY: callers label, they
    never delete or rewrite the snapshot."""
    if nxt.monotonic_s < prev.monotonic_s:
        raise JumpError("monotonic_went_backwards")
    if max_walking_mps > max_vehicle_mps:
        raise JumpError("thresholds_inverted")

    distance = haversine_m(prev.latitude, prev.longitude,
                           nxt.latitude, nxt.longitude)
    dt = nxt.monotonic_s - prev.monotonic_s
    if dt <= 0:
        return Verdict.UNKNOWN, None
    speed = distance / dt
    if speed <= max_walking_mps:
        if distance <= 0.0:
            return Verdict.STATIONARY, 0.0
        return Verdict.PLAUSIBLE_WALK, speed
    if speed <= max_vehicle_mps:
        return Verdict.PLAUSIBLE_VEHICLE, speed
    return Verdict.JUMP_IMPLAUSIBLE, speed


def advise_burst(fixes: list[LocationFix],
                 max_walking_mps: float = MAX_WALKING_MPS,
                 max_vehicle_mps: float = MAX_VEHICLE_MPS
                 ) -> list[tuple[str, float | None]]:
    """Consecutive-pair advisories over a burst (B13 companion):
    monotonic input order is enforced; each pair is judged
    independently so one bad transition cannot poison the rest."""
    if not fixes:
        return []
    out: list[tuple[str, float | None]] = []
    for i in range(1, len(fixes)):
        out.append(advise_transition(
            fixes[i - 1], fixes[i],
            max_walking_mps, max_vehicle_mps))
    return out
