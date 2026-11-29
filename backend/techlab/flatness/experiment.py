"""TM-06 D10: wall/floor FLATNESS experiment (isolated techlab).

Flatness of a sampled surface (a wall or floor measured as a
point cloud) against its BEST-FIT plane:

  1. fit the reference plane (least-squares over the sample)
  2. residuals = signed point-to-plane distances
  3. flatness metrics, each HONEST about what it assumes:
       - peak_to_valley = max(residual) - min(residual): the
         classic spec-sheet number; NO distributional assumption
       - rms = sqrt(mean(r^2)): assumes the surface errors are
         spread, not clumped
       - sample_size + the small-sample flag (< 30 points: the
         numbers are indicative only - stated, never hidden)

The experiment reports numbers over IMPORTED points only; no
sensor accuracy claims (that stays the calibration domain).

This is EXPERIMENTAL: not production geometry; promotion is a
product review.
"""

from __future__ import annotations

import math
from dataclasses import dataclass

Point3 = tuple[float, float, float]


class FlatnessError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


@dataclass(frozen=True)
class PlaneFit:
    """Least-squares best-fit plane: origin = centroid, normal =
    the eigenvector of the covariance matrix with the smallest
    eigenvalue."""
    origin: Point3
    normal: Point3
    eigenvalue: float          # the smallest: the spread normal to
                               # the plane (sum of squared
                               # residuals == n * eigenvalue)

    def signed_distance(self, p: Point3) -> float:
        ox, oy, oz = self.origin
        nx, ny, nz = self.normal
        return (nx * (p[0] - ox) + ny * (p[1] - oy)
                + nz * (p[2] - oz))


def fit_plane(points: list[Point3]) -> PlaneFit:
    """Least-squares plane fit: centroid + smallest-eigenvector
    of the covariance matrix via numpy.linalg.eigh (exact for
    symmetric matrices; the earlier hand-written Cardano root
    had precision bugs the exact-math pins caught immediately)."""
    if len(points) < 3:
        raise FlatnessError("too_few_points",
                            f"{len(points)} < 3")
    import numpy as np

    arr = np.asarray(points, dtype=float)
    centroid = arr.mean(axis=0)
    centered = arr - centroid
    cov = (centered.T @ centered) / len(points)
    eigenvalues, eigenvectors = np.linalg.eigh(cov)
    smallest_idx = int(np.argmin(eigenvalues))
    smallest = float(eigenvalues[smallest_idx])
    # degeneracy guard: the surface must SPAN two dimensions.
    # The middle eigenvalue must be meaningfully above the
    # smallest (a line has TWO near-zero eigenvalues; a plane has
    # one). Ratio check relative to the largest eigenvalue.
    largest = float(eigenvalues[-1])
    middle = float(eigenvalues[1])
    if largest <= 1e-18 \
            or middle <= max(largest * 1e-9, 1e-18):
        raise FlatnessError("degenerate_surface",
                            "points do not span a plane "
                            f"(eigenvalues {eigenvalues})")
    normal_arr = eigenvectors[:, smallest_idx]
    normal = (float(normal_arr[0]), float(normal_arr[1]),
              float(normal_arr[2]))
    norm = math.sqrt(sum(c * c for c in normal))
    if norm < 1e-18:
        raise FlatnessError("degenerate_surface",
                            "points do not span a plane")
    return PlaneFit(
        origin=(float(centroid[0]), float(centroid[1]),
                float(centroid[2])),
        normal=(normal[0] / norm, normal[1] / norm,
                 normal[2] / norm),
        eigenvalue=smallest)


@dataclass(frozen=True)
class FlatnessReport:
    n: int
    peak_to_valley: float
    rms: float
    small_sample: bool           # n < 30: indicative only
    max_positive: float          # worst bump above the plane
    max_negative: float          # worst dip below

    @property
    def indicative_only(self) -> str:
        if self.small_sample:
            return ("sample < 30 points - indicative only; "
                    "collect more samples before quoting")
        return "adequate sample"


def flatness(points: list[Point3]) -> FlatnessReport:
    """The D10 experiment: fit + residuals + the honest metrics."""
    if len(points) < 3:
        raise FlatnessError("too_few_points",
                            f"{len(points)} < 3")
    for p in points:
        if not all(math.isfinite(c) for c in p):
            raise FlatnessError("non_finite_point", str(p))
    plane = fit_plane(points)
    residuals = [plane.signed_distance(p) for p in points]
    pv = max(residuals) - min(residuals)
    rms = math.sqrt(sum(r * r for r in residuals)
                    / len(residuals))
    return FlatnessReport(
        n=len(points),
        peak_to_valley=pv,
        rms=rms,
        small_sample=len(points) < 30,
        max_positive=max(residuals),
        max_negative=min(residuals))
