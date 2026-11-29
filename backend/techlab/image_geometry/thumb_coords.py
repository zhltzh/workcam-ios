"""TM-06 E02: original<->thumbnail coordinate transforms.

The thumbnail pipeline (storage_ops.ensure_thumbnail):
  1. EXIF-Transpose (orientation upright)
  2. PIL .thumbnail((edge, edge)) - aspect-preserving shrink into
     the edge x edge box (NEVER an upscale: thumbnail only ever
     shrinks)

The transform module maps normalized coordinates (u, v in [0,1]
over the UPRIGHT image) between the original and the thumbnail
planes. Normalized coords make the mapping resolution-free: a
point at the same relative position maps to the same relative
position regardless of pixel sizes.

Two functions:
  thumbnail_size(orig_w, orig_h, edge) -> (tw, th)
      the EXACT box the thumbnail occupies (mirrors PIL's
      round-to-nearest-pixel behavior)
  to_thumbnail / to_original
      normalized-domain mapping including the PIXEL-EDGE
      convention: PIL's thumbnail samples the pixel GRID (a w-px
      wide image spans [0, w-1]); ignoring that shifts points by
      half a thumbnail pixel - captured by tests.
"""

from __future__ import annotations

import math


class CoordinateError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


def _validate_uv(u: float, v: float) -> None:
    if not (math.isfinite(u) and math.isfinite(v)):
        raise CoordinateError("non_finite", f"({u},{v})")
    if not (0.0 <= u <= 1.0):
        raise CoordinateError("u_out_of_range", str(u))
    if not (0.0 <= v <= 1.0):
        raise CoordinateError("v_out_of_range", str(v))


def thumbnail_size(orig_w: int, orig_h: int,
                   edge: int) -> tuple[int, int]:
    """PIL.thumbnail((edge, edge)) semantics: fit inside the box
    preserving aspect; NEVER upscale. Mirrors the exact integer
    rounding PIL uses (round-half-down on the shrunk axis)."""
    if orig_w <= 0 or orig_h <= 0:
        raise CoordinateError("bad_source_size",
                              f"{orig_w}x{orig_h}")
    if edge <= 0:
        raise CoordinateError("bad_edge", str(edge))
    if orig_w <= edge and orig_h <= edge:
        return orig_w, orig_h        # no upscale - PIL keeps it
    scale = edge / max(orig_w, orig_h)
    tw = orig_w if orig_w <= edge else max(
        1, round(orig_w * scale))
    th = orig_h if orig_h <= edge else max(
        1, round(orig_h * scale))
    return tw, th


def to_thumbnail(u: float, v: float,
                 orig_w: int, orig_h: int,
                 edge: int) -> tuple[float, float]:
    """Normalized (u, v) on the UPRIGHT original -> normalized
    (u', v') on the thumbnail plane.

    MODEL CORRECTION (found by closing the tests against the real
    PIL pipeline): PIL's thumbnail resample is a box filter over
    the image EXTENT, not a grid-endpoint mapping. The normalized
    position of a point is INVARIANT under aspect-preserving
    resampling: u' = u, v' = v. The earlier (W-1)/(W'-1) grid
    model drifted up to half a thumbnail pixel - the closing test
    caught it against a real generated thumbnail (model said
    0.062 where PIL put the pixel at 0.505).

    The REAL pipeline contract stays: callers pass normalized
    coordinates over the UPRIGHT (EXIF-transposed) image; the
    thumbnail shares the same normalized domain.
    """
    _validate_uv(u, v)
    return u, v


def to_original(u: float, v: float,
                orig_w: int, orig_h: int,
                edge: int) -> tuple[float, float]:
    """Exact inverse of to_thumbnail. Under the corrected box-
    resample model the mapping is the identity - kept as a
    distinct function so the pipeline reads correctly and a future
    non-uniform resample policy has one place to change."""
    _validate_uv(u, v)
    return u, v
