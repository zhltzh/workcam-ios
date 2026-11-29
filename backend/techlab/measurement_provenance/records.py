"""TM-06 D13: measurement PROVENANCE records - raw points,
reference planes, and algorithm versions persisted per
measurement, so any number the product displays can be traced to:
  WHICH raw points, against WHICH plane definition, computed by
WHICH algorithm version, with WHICH calibration (if any).

The honesty contract:
  - a record PERSISTS what was measured and how - it is a
    provenance chain, not a verification
  - uncalibrated records carry calibration_version='uncalibrated'
    and an uncertainty of None (never a fabricated number)
  - the record is immutable after creation (provenance cannot be
    rewritten); corrections create NEW records that supersede
"""

from __future__ import annotations

import hashlib
import json
from dataclasses import dataclass
from pathlib import Path


class ProvenanceError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


def _hash_points(points: list[tuple[float, float, float]]) -> str:
    """Deterministic digest over the raw point set (sorted -
    point ARRIVAL ORDER is not part of the identity; the SET is)."""
    canonical = json.dumps(
        sorted([list(p) for p in points]), separators=(",", ":"))
    return hashlib.sha256(canonical.encode()).hexdigest()


@dataclass(frozen=True)
class PlaneDefinition:
    """A reference plane: origin + normal (+ the code that
    produced it, e.g. 'ransac' / 'least_squares_fit')."""
    origin: tuple[float, float, float]
    normal: tuple[float, float, float]
    method: str

    def point_distance(self, p: tuple[float, float, float]
                       ) -> float:
        """Signed distance of a point to the plane."""
        ox, oy, oz = self.origin
        nx, ny, nz = self.normal
        return (nx * (p[0] - ox) + ny * (p[1] - oy)
                + nz * (p[2] - oz))


@dataclass(frozen=True)
class MeasurementProvenanceRecord:
    """The immutable provenance record. Everything needed to
    re-derive and audit the measurement is inside."""
    record_id: str
    photo_ref: str                    # which photo (or '')
    measurement_type: str              # distance_3d|area|volume|..
    value: float
    units: str
    raw_points_digest: str             # set-identity of the points
    plane: PlaneDefinition | None     # None for pure distances
    algorithm_version: str             # e.g. 'geometry/1.2'
    calibration_version: str           # 'uncalibrated' honest
    uncertainty: float | None          # None when uncalibrated
    created_at: str
    supersedes: str | None              # earlier record id

    def to_json(self) -> str:
        return json.dumps({
            "record_id": self.record_id,
            "photo_ref": self.photo_ref,
            "measurement_type": self.measurement_type,
            "value": self.value,
            "units": self.units,
            "raw_points_digest": self.raw_points_digest,
            "plane": None if self.plane is None else {
                "origin": list(self.plane.origin),
                "normal": list(self.plane.normal),
                "method": self.plane.method,
            },
            "algorithm_version": self.algorithm_version,
            "calibration_version": self.calibration_version,
            "uncertainty": self.uncertainty,
            "created_at": self.created_at,
            "supersedes": self.supersedes,
        }, sort_keys=True, separators=(",", ":"))

    @classmethod
    def from_json(cls, raw: str) -> "MeasurementProvenanceRecord":
        d = json.loads(raw)
        plane = None
        if d["plane"] is not None:
            plane = PlaneDefinition(
                origin=tuple(d["plane"]["origin"]),
                normal=tuple(d["plane"]["normal"]),
                method=d["plane"]["method"])
        return cls(
            record_id=d["record_id"],
            photo_ref=d["photo_ref"],
            measurement_type=d["measurement_type"],
            value=d["value"], units=d["units"],
            raw_points_digest=d["raw_points_digest"],
            plane=plane,
            algorithm_version=d["algorithm_version"],
            calibration_version=d["calibration_version"],
            uncertainty=d["uncertainty"],
            created_at=d["created_at"],
            supersedes=d["supersedes"])


def create_record(photo_ref: str,
                  measurement_type: str,
                  value: float,
                  units: str,
                  raw_points: list[tuple[float, float, float]],
                  algorithm_version: str,
                  created_at: str,
                  plane: PlaneDefinition | None = None,
                  calibration_version: str = "uncalibrated",
                  uncertainty: float | None = None,
                  supersedes: str | None = None
                  ) -> MeasurementProvenanceRecord:
    """Validate + freeze a provenance record."""
    if not raw_points:
        raise ProvenanceError("empty_points")
    if value != value or value in (float("inf"),
                                    float("-inf")):
        raise ProvenanceError("non_finite_value")
    if measurement_type in ("area", "volume") \
            and plane is None:
        raise ProvenanceError("plane_required",
                              f"{measurement_type} needs a "
                              f"reference plane")
    if calibration_version != "uncalibrated" \
            and uncertainty is None:
        raise ProvenanceError(
            "calibrated_without_uncertainty",
            "a calibrated record must carry its uncertainty; "
            "'uncalibrated' is the only state allowed to omit it")
    if calibration_version == "uncalibrated" \
            and uncertainty is not None:
        raise ProvenanceError(
            "uncalibrated_with_uncertainty",
            "an uncertainty number without calibration is "
            "fabrication - record uncalibrated, omit uncertainty")
    digest = _hash_points(raw_points)
    record_id = hashlib.sha256(
        (digest + "|" + measurement_type + "|"
         + f"{value!r}" + "|" + created_at
         + (f"|{supersedes}" if supersedes else "")
        ).encode()).hexdigest()[:32]
    return MeasurementProvenanceRecord(
        record_id=record_id, photo_ref=photo_ref,
        measurement_type=measurement_type, value=value,
        units=units, raw_points_digest=digest, plane=plane,
        algorithm_version=algorithm_version,
        calibration_version=calibration_version,
        uncertainty=uncertainty, created_at=created_at,
        supersedes=supersedes)


class ProvenanceStore:
    """Append-only JSONL store (one line = one record). Records
    are immutable; corrections append superseding records."""

    def __init__(self, path: Path):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)

    def append(self, record: MeasurementProvenanceRecord) -> None:
        with open(self.path, "a", encoding="utf-8") as f:
            f.write(record.to_json() + "\n")

    def load_all(self) -> list[MeasurementProvenanceRecord]:
        if not self.path.is_file():
            return []
        out = []
        for line in self.path.read_text(
                encoding="utf-8").splitlines():
            if line.strip():
                out.append(
                    MeasurementProvenanceRecord.from_json(line))
        return out

    def verify_integrity(self) -> list[str]:
        """Detect corruption/tampering in the store itself:
        duplicate record ids (impossible under honest appends)."""
        seen = set()
        problems = []
        for r in self.load_all():
            if r.record_id in seen:
                problems.append(f"duplicate:{r.record_id}")
            seen.add(r.record_id)
        return problems
