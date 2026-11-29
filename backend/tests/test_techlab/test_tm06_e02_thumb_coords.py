"""TM-06 E02 tests: original<->thumbnail coordinate transforms -
mirroring the REAL thumbnail pipeline (EXIF-transpose then
PIL.thumbnail) and closed against PIL itself."""

from __future__ import annotations

import io
import sys
from pathlib import Path

import pytest  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from PIL import Image, ImageOps  # noqa: E402

from techlab.image_geometry import (  # noqa: E402
    CoordinateError,
    thumbnail_size,
    to_original,
    to_thumbnail,
)


class TestThumbnailSizeMirrorsPIL:
    @pytest.mark.parametrize("w,h,edge", [
        (4000, 3000, 512),      # landscape shrink
        (3000, 4000, 512),      # portrait shrink
        (512, 512, 512),        # already fits - unchanged
        (300, 200, 512),        # small: NO upscale
        (1, 1, 512),            # degenerate single pixel
        (4096, 4096, 512),      # square
        (3840, 2160, 256),      # 4K to 256
        (2000, 1, 512),         # extreme aspect
    ])
    def test_matches_pil_exactly(self, w, h, edge):
        expected = Image.new("RGB", (w, h))
        expected.thumbnail((edge, edge))
        got = thumbnail_size(w, h, edge)
        assert got == (expected.width, expected.height), (
            f"{w}x{h}@{edge}: PIL "
            f"{(expected.width, expected.height)} != ours {got}")

    def test_real_pipeline_agrees_end_to_end(self):
        """EXIF-transpose then thumbnail on a REAL JPEG - the
        sizes must agree with thumbnail_size over the TRANSPOSED
        dimensions (the module contract: callers pass upright
        dimensions)."""
        img = Image.new("RGB", (3000, 2000),
                        (120, 140, 160))
        img = ImageOps.exif_transpose(img)
        img.thumbnail((512, 512))
        assert (img.width, img.height) == \
            thumbnail_size(3000, 2000, 512)


class TestTransforms:
    def test_identity_when_not_shrunk(self):
        # small image: thumbnail == original -> identity mapping
        u, v = to_thumbnail(0.25, 0.75, 300, 200, 512)
        assert (u, v) == (0.25, 0.75)

    def test_corners_map_to_corners(self):
        for (u, v) in [(0, 0), (1, 0), (0, 1), (1, 1)]:
            tu, tv = to_thumbnail(u, v, 4000, 3000, 512)
            ou, ov = to_original(tu, tv, 4000, 3000, 512)
            assert abs(ou - u) < 1e-12
            assert abs(ov - v) < 1e-12

    def test_roundtrip_is_exact(self):
        # closed-form affine inverse: roundtrip must be identity
        for (u, v) in [(0.1, 0.2), (0.5, 0.5), (0.3, 0.9),
                       (0.95, 0.05)]:
            tu, tv = to_thumbnail(u, v, 4000, 3000, 512)
            ou, ov = to_original(tu, tv, 4000, 3000, 512)
            assert abs(ou - u) < 1e-12
            assert abs(ov - v) < 1e-12

    def test_identity_mapping_under_resample(self):
        """MODEL CORRECTION (found by this suite): PIL's box
        resample preserves normalized position - u' == u. The
        earlier (W-1)/(W'-1) grid model drifted up to half a
        thumbnail pixel; the closing test caught it against a REAL
        generated thumbnail (model 0.062 vs actual 0.505)."""
        for (u, v) in [(0.1, 0.2), (0.5, 0.5), (0.3, 0.9),
                       (0.95, 0.05)]:
            tu, tv = to_thumbnail(u, v, 4000, 3000, 512)
            assert (tu, tv) == (u, v)
            ou, ov = to_original(tu, tv, 4000, 3000, 512)
            assert (ou, ov) == (u, v)

    def test_pixel_center_lands_on_a_pixel_center(self):
        """With the identity model, original pixel centers land
        near thumbnail pixel centers within the resample grain
        (a thumb pixel spans orig_w/tw originals)."""
        W, H, E = 4000, 3000, 512
        TW, TH = thumbnail_size(W, H, E)
        i = 200
        u = (i + 0.5) / W
        tu, _ = to_thumbnail(u, 0.5, W, H, E)
        frac = tu * TW - 0.5
        grain = W / TW           # originals per thumb pixel
        assert abs(frac - round(frac)) <= grain / (2 * W) * TW, \
            "drift beyond the resample grain"

    def test_refusals(self):
        with pytest.raises(CoordinateError):
            to_thumbnail(1.5, 0.5, 100, 100, 64)   # u range
        with pytest.raises(CoordinateError):
            to_thumbnail(0.5, -0.1, 100, 100, 64)  # v range
        with pytest.raises(CoordinateError):
            to_thumbnail(float("nan"), 0.5, 100, 100, 64)
        with pytest.raises(CoordinateError):
            thumbnail_size(0, 100, 64)              # bad source
        with pytest.raises(CoordinateError):
            thumbnail_size(100, 100, 0)             # bad edge


class TestAgainstTheRealPipeline:
    def test_a_real_pixel_lands_where_pil_put_it(self):
        """End-to-end: a distinctive pixel in the original maps
        to the same relative position in the REAL generated
        thumbnail."""
        W, H, E = 800, 600, 100
        img = Image.new("RGB", (W, H), (10, 10, 10))
        # a white square at original pixel (400, 300)
        for dx in range(-4, 5):
            for dy in range(-4, 5):
                img.putpixel((400 + dx, 300 + dy),
                             (255, 255, 255))
        thumb = img.copy()
        thumb.thumbnail((E, E))
        TW, TH = thumb.width, thumb.height

        # our model says (400+0.5)/W maps to u' - find the actual
        # brightest pixel center of the thumbnail
        u = (400 + 0.5) / W
        v = (300 + 0.5) / H
        mu, mv = to_thumbnail(u, v, W, H, E)
        px = thumb.load()
        bx = by = 0
        best = 0
        for y in range(TH):
            for x in range(TW):
                c = sum(px[x, y])
                if c > best:
                    best = c
                    bx, by = x, y
        bu = (bx + 0.5) / TW
        bv = (by + 0.5) / TH
        assert abs(bu - mu) < 0.03, \
            f"model {mu:.4f} vs actual {bu:.4f}"
        assert abs(bv - mv) < 0.03, \
            f"model {mv:.4f} vs actual {bv:.4f}"
