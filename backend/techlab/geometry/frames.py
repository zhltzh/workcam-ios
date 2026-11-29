"""TM-06 D01: unified 3D coordinate systems, units and transform
matrices - the foundation the measurement SDK composes on.

Conventions (matching the existing geometry suite + Apple ARKit):
  - RIGHT-HANDED world: +X east, +Y up, +Z south (ARKit's
    gravity-aligned convention)
  - points are (x, y, z) tuples in METERS (the single storage
    unit; conversions happen at the boundary)
  - rotations: 3x3 matrices, column-major application
    (v' = R @ v)

The honesty contract:
  - unit conversion converts VALUES, never silently re-labels a
    point's unit: convert_points returns new points + the target
    unit string; mixing unitless points is a named refusal
  - transforms are exact math over floats; no claimed sensor
    accuracy anywhere (that stays Mac's calibration domain)
"""

from __future__ import annotations

import math
from dataclasses import dataclass

Point3 = tuple[float, float, float]

SUPPORTED_UNITS = {"m", "cm", "mm", "ft", "in"}
_TO_METERS = {"m": 1.0, "cm": 0.01, "mm": 0.001,
              "ft": 0.3048, "in": 0.0254}


class CoordinateError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


def _validate_point(p: Point3) -> None:
    for c in p:
        if not math.isfinite(c):
            raise CoordinateError("non_finite", str(p))


# ------------------------------------------------------ transforms

Matrix3 = tuple[tuple[float, float, float],
               tuple[float, float, float],
               tuple[float, float, float]]

IDENTITY: Matrix3 = ((1.0, 0.0, 0.0),
                     (0.0, 1.0, 0.0),
                     (0.0, 0.0, 1.0))


def matmul(a: Matrix3, b: Matrix3) -> Matrix3:
    """Row-major 3x3 product."""
    return tuple(
        tuple(sum(a[i][k] * b[k][j] for k in range(3))
              for j in range(3))
        for i in range(3))


def apply(r: Matrix3, p: Point3) -> Point3:
    """v' = R @ v (no translation - pure rotation)."""
    _validate_point(p)
    return tuple(          # type: ignore[return-value]
        sum(r[i][k] * p[k] for k in range(3))
        for i in range(3))


def rotation_x(deg: float) -> Matrix3:
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return ((1.0, 0.0, 0.0),
            (0.0, c, -s),
            (0.0, s, c))


def rotation_y(deg: float) -> Matrix3:
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return ((c, 0.0, s),
            (0.0, 1.0, 0.0),
            (-s, 0.0, c))


def rotation_z(deg: float) -> Matrix3:
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return ((c, -s, 0.0),
            (s, c, 0.0),
            (0.0, 0.0, 1.0))


def quaternion_to_matrix(qx: float, qy: float, qz: float,
                         qw: float) -> Matrix3:
    """ARKit's simd_quatf convention (x, y, z, w) -> rotation
    matrix. Invalid (zero) quaternions are a named refusal."""
    n = qx * qx + qy * qy + qz * qz + qw * qw
    if n < 1e-18:
        raise CoordinateError("degenerate_quaternion",
                              f"norm {n}")
    s = 2.0 / n
    return (
        (1.0 - s * (qy * qy + qz * qz),
         s * (qx * qy - qz * qw),
         s * (qx * qz + qy * qw)),
        (s * (qx * qy + qz * qw),
         1.0 - s * (qx * qx + qz * qz),
         s * (qy * qz - qx * qw)),
        (s * (qx * qz - qy * qw),
         s * (qy * qz + qx * qw),
         1.0 - s * (qx * qx + qy * qy)),
    )


# ------------------------------------------------------ frames

@dataclass(frozen=True)
class Frame:
    """A coordinate frame: a named rotation (orientation of this
    frame's axes in the WORLD frame)."""
    name: str
    rotation: Matrix3


def transform_between(source: Frame, target: Frame) -> Matrix3:
    """The rotation carrying points FROM source frame INTO target
    frame: R_t^-1 @ R_s (rotations are orthogonal)."""
    rt = target.rotation
    # inverse = transpose for rotations
    rt_inv = tuple(tuple(rt[j][i] for j in range(3))
                   for i in range(3))
    return matmul(rt_inv, source.rotation)


def to_world(point: Point3, frame: Frame) -> Point3:
    """Express a point measured in `frame` as world coordinates."""
    return apply(frame.rotation, point)


# ------------------------------------------------------ units

def convert_points(points: list[Point3],
                   from_unit: str,
                   to_unit: str
                   ) -> tuple[list[Point3], str]:
    """Convert a point CLOUD between supported units. Returns the
    converted points AND the unit they are now in - the caller
    must carry the label; unitless points are how accidents
    happen."""
    if from_unit not in SUPPORTED_UNITS:
        raise CoordinateError("unsupported_unit", from_unit)
    if to_unit not in SUPPORTED_UNITS:
        raise CoordinateError("unsupported_unit", to_unit)
    if not points:
        raise CoordinateError("empty_points")
    factor = _TO_METERS[from_unit] / _TO_METERS[to_unit]
    out = []
    for p in points:
        _validate_point(p)
        out.append((p[0] * factor, p[1] * factor, p[2] * factor))
    return out, to_unit
