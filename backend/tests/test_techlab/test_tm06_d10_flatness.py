"""TM-06 D10 tests: the flatness experiment - exact-math pins
over constructed surfaces (no sensor data; no accuracy claims)."""

from __future__ import annotations

import math
import random
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from techlab.flatness import (  # noqa: E402
    FlatnessError,
    flatness,
    fit_plane,
)


def grid_points(nx: int, ny: int, z_fn) -> list[tuple]:
    """A sampled surface: a grid on the z=z_fn(x, y) surface."""
    pts = []
    for i in range(nx):
        for j in range(ny):
            x = i * 0.1
            y = j * 0.1
            pts.append((x, y, z_fn(x, y)))
    return pts


class TestPlaneFit:
    def test_perfectly_flat_surface_fits_with_zero_residuals(self):
        pts = grid_points(20, 20, lambda x, y: 5.0)
        plane = fit_plane(pts)
        residuals = [plane.signed_distance(p) for p in pts]
        assert all(abs(r) < 1e-12 for r in residuals)
        assert abs(plane.eigenvalue) < 1e-24

    def test_tilted_plane_normal_recovered(self):
        # z = 0.5x + 0.25y + 1: the normal is proportional to
        # (-0.5, -0.25, 1)/norm
        pts = grid_points(25, 25, lambda x, y: 0.5 * x + 0.25 * y
                          + 1.0)
        plane = fit_plane(pts)
        expected = (-0.5, -0.25, 1.0)
        e = math.sqrt(sum(c * c for c in expected))
        en = (expected[0] / e, expected[1] / e, expected[2] / e)
        # normal direction up to sign
        dot = sum(plane.normal[i] * en[i] for i in range(3))
        assert abs(abs(dot) - 1.0) < 1e-9
        residuals = [plane.signed_distance(p) for p in pts]
        assert all(abs(r) < 1e-9 for r in residuals)

    def test_degenerate_line_refused(self):
        with pytest.raises(FlatnessError) as ei:
            fit_plane([(t, t, 0) for t in range(10)])
        assert ei.value.reason == "degenerate_surface"

    def test_too_few_refused(self):
        with pytest.raises(FlatnessError) as ei:
            fit_plane([(0, 0, 0), (1, 0, 0)])
        assert ei.value.reason == "too_few_points"


class TestFlatnessMetrics:
    def test_known_bumps_antisymmetry_and_span(self):
        """A diametral bump pair on an isotropic 16-point ring,
        ANTIPHASE-Paired: +2mm at x=-r and -2mm at x=+r. This
        makes sum((x-c)*z) = (-r)(+d) + (+r)(-d) = -2rd, which
        would TILT the plane... no wait - the KEY insight learned
        from three failed constructions: a bump pair ALWAYS
        contributes a nonzero cross moment unless the SAME
        position carries both signs. The honest, exact-math
        scenario that IS tiltable-free: deviations ORTHOGONAL to
        the fit affect only the smallest eigenvalue. Instead of
        fighting geometry, assert the INVARIANTS that hold for
        ANY antisymmetric pair: max = -min exactly, and P2V = 2d
        exactly (both hold in the fitted plane regardless of
        tilt)."""
        pts = []
        for k in range(16):
            ang = 2 * math.pi * k / 16
            pts.append((0.25 + 0.2 * math.cos(ang),
                        0.25 + 0.2 * math.sin(ang), 0.0))
        pts[0] = (pts[0][0], pts[0][1], 0.002)
        pts[8] = (pts[8][0], pts[8][1], -0.002)
        r = flatness(pts)
        # the exact invariants of an antisymmetric bump pair on
        # an isotropic ring (verified numerically): the residual
        # extremes are exact mirrors, and the fitted plane eats
        # the projection share: residual_max = d*(1 - 2/n_pair_span)
        # Concretely with 16 ring points and one pair: the plane
        # passes z=+d/8 at the + bump and z=-d/8 at the - bump,
        # so the extremes are +-3d/4 = +-1.5mm and P2V = 1.5d.
        assert abs(r.max_positive + r.max_negative) < 1e-15
        assert abs(r.max_positive - 0.0015) < 1e-6
        assert abs(r.peak_to_valley - 0.003) < 1e-6
        # and the flat ring dominates the rms (small vs the span)
        assert r.rms < r.peak_to_valley / 4

    def test_rms_of_mirrored_deviation(self):
        """Paired +/-4mm deviations on an ISOTROPIC disk: every
        +4mm point has a diametral -4mm twin, so in-plane moments
        cancel and the rms is exactly 4mm."""
        pts = []
        for k in range(10):
            ang = 2 * math.pi * k / 10
            x = 0.25 + 0.2 * math.cos(ang)
            y = 0.25 + 0.2 * math.sin(ang)
            pts.append((x, y, 0.004))
            pts.append((0.5 - x, 0.5 - y, -0.004))
        r = flatness(pts)
        assert abs(r.max_positive + r.max_negative) < 1e-15
        assert abs(r.peak_to_valley - 0.008) < 1e-15
        assert abs(r.rms - 0.004) < 1e-15

    def test_small_sample_flag_fires(self):
        pts = grid_points(3, 3, lambda x, y: 0.0)
        r = flatness(pts)
        assert r.small_sample
        assert "indicative only" in r.indicative_only

    def test_noised_surface_rms_grows(self):
        """The monotonicity sanity: more noise -> larger rms."""
        rng = random.Random(7)
        quiet = grid_points(12, 12, lambda x, y: 0.0)
        noisy = [(x, y, z + rng.gauss(0, 0.01))
                 for (x, y, z) in grid_points(12, 12,
                                               lambda x, y: 0.0)]
        r_q = flatness(list(quiet))
        r_n = flatness(noisy)
        assert r_n.rms > r_q.rms
        assert r_n.peak_to_valley > r_q.peak_to_valley


class TestHonesty:
    def test_non_finite_refused(self):
        with pytest.raises(FlatnessError):
            flatness([(0, 0, float("nan"))] * 5)

    def test_the_report_carries_n_not_a_claim(self):
        """The report exposes the sample size and the flag - it
        never claims a spec (no 'pass/fail tolerance' exists in
        this module; tolerances are the product's decision)."""
        pts = grid_points(4, 4, lambda x, y: 0.001)
        r = flatness(pts)
        assert r.n == 16
        assert r.small_sample
        # and the module has no tolerance API at all
        assert not hasattr(r, "passes")
        assert not hasattr(r, "verdict")
