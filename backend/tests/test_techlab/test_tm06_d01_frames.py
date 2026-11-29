"""TM-06 D01 tests: unified coordinates, transforms and units.
Exact-math pins (0/90/180-degree rotations, known quaternion
conversions, unit round trips) + the named-refusal matrix."""

from __future__ import annotations

import math
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from techlab.geometry.frames import (  # noqa: E402
    CoordinateError,
    Frame,
    IDENTITY,
    apply,
    convert_points,
    matmul,
    quaternion_to_matrix,
    rotation_x,
    rotation_y,
    rotation_z,
    to_world,
    transform_between,
)


def approx_tuple(a, b, tol=1e-9):
    return all(abs(x - y) <= tol for x, y in zip(a, b))


class TestRotations:
    def test_identity_leaves_points_unchanged(self):
        p = (1.25, -3.5, 7.0)
        assert apply(IDENTITY, p) == p

    def test_90_degree_x_rotation(self):
        p = (0.0, 1.0, 0.0)
        got = apply(rotation_x(90), p)
        assert approx_tuple(got, (0.0, 0.0, 1.0), 1e-12)

    def test_90_degree_y_rotation(self):
        p = (1.0, 0.0, 0.0)
        got = apply(rotation_y(90), p)
        assert approx_tuple(got, (0.0, 0.0, -1.0), 1e-12)

    def test_90_degree_z_rotation(self):
        p = (1.0, 0.0, 0.0)
        got = apply(rotation_z(90), p)
        assert approx_tuple(got, (0.0, 1.0, 0.0), 1e-12)

    def test_180_twice_is_identity(self):
        r = rotation_z(180)
        p = (1.0, 2.0, 3.0)
        twice = apply(r, apply(r, p))
        assert approx_tuple(twice, p, 1e-9)

    def test_180_once_flips_xy(self):
        r = rotation_z(180)
        p = (1.0, 2.0, 3.0)
        once = apply(r, p)
        assert approx_tuple(once, (-1.0, -2.0, 3.0), 1e-9)

    def test_composition_matches_matrix_product(self):
        rx, ry = rotation_x(30), rotation_y(45)
        composed = matmul(rx, ry)
        p = (0.7, -0.2, 0.9)
        direct = apply(rx, apply(ry, p))
        via_matrix = apply(composed, p)
        assert approx_tuple(direct, via_matrix, 1e-12)


class TestQuaternions:
    def test_identity_quaternion(self):
        r = quaternion_to_matrix(0, 0, 0, 1)
        p = (1.0, 2.0, 3.0)
        assert approx_tuple(apply(r, p), p, 1e-12)

    def test_z_quaternion_agrees_with_rotation_z(self):
        # 90 deg about Z: (x,y,z,w) = (0,0,sin45,cos45)
        q = quaternion_to_matrix(0, 0, math.sqrt(0.5),
                                 math.sqrt(0.5))
        p = (1.0, 0.0, 0.0)
        got = apply(q, p)
        assert approx_tuple(got, (0.0, 1.0, 0.0), 1e-12)

    def test_degenerate_quaternion_refused(self):
        with pytest.raises(CoordinateError) as ei:
            quaternion_to_matrix(0, 0, 0, 0)
        assert ei.value.reason == "degenerate_quaternion"

    def test_x_quaternion_agrees_with_rotation_x(self):
        ang = 37.0
        s, c = math.sin(math.radians(ang) / 2), \
            math.cos(math.radians(ang) / 2)
        q = quaternion_to_matrix(s, 0, 0, c)
        r = rotation_x(ang)
        p = (0.3, 1.0, -0.6)
        assert approx_tuple(apply(q, p), apply(r, p), 1e-12)


class TestFrames:
    def test_transform_between_inverse_frames(self):
        f_world = Frame("world", IDENTITY)
        f_rot = Frame("rotated", rotation_z(90))
        fwd = transform_between(f_world, f_rot)
        p = (1.0, 0.0, 0.0)
        # world -> rotated frame: the point appears rotated -90
        got = apply(fwd, p)
        assert approx_tuple(got, (0.0, -1.0, 0.0), 1e-12)
        # and back
        back = transform_between(f_rot, f_world)
        assert approx_tuple(apply(back, got), p, 1e-12)

    def test_to_world_applies_frame_orientation(self):
        f = Frame("camera", rotation_y(90))
        # a point 1m along the frame's +X is 1m along world -Z
        p = (1.0, 0.0, 0.0)
        got = to_world(p, f)
        assert approx_tuple(got, (0.0, 0.0, -1.0), 1e-12)


class TestUnits:
    def test_cm_to_m(self):
        pts, unit = convert_points([(100, 200, 300)], "cm", "m")
        assert unit == "m"
        assert approx_tuple(pts[0], (1.0, 2.0, 3.0))

    def test_roundtrip_preserves_values(self):
        src = [(1.0, 2.0, 3.0), (-0.5, 0.25, 1.5)]
        mid, u1 = convert_points(src, "m", "ft")
        back, u2 = convert_points(mid, "ft", "m")
        assert u1 == "ft" and u2 == "m"
        for s, b in zip(src, back):
            assert approx_tuple(s, b, 1e-9)

    def test_mm_to_in_known_value(self):
        # 25.4 mm == 1 in exactly (definition)
        pts, unit = convert_points([(25.4, 0.0, 0.0)], "mm", "in")
        assert unit == "in"
        assert approx_tuple(pts[0], (1.0, 0.0, 0.0), 1e-12)

    def test_unsupported_units_refused_by_name(self):
        with pytest.raises(CoordinateError) as ei:
            convert_points([(1, 2, 3)], "furlong", "m")
        assert ei.value.reason == "unsupported_unit"
        with pytest.raises(CoordinateError):
            convert_points([(1, 2, 3)], "m", "yards")

    def test_empty_cloud_refused(self):
        with pytest.raises(CoordinateError) as ei:
            convert_points([], "m", "cm")
        assert ei.value.reason == "empty_points"

    def test_non_finite_refused(self):
        with pytest.raises(CoordinateError):
            convert_points([(float("inf"), 0, 0)], "m", "cm")
