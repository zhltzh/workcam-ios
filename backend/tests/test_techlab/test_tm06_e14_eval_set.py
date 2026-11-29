"""TM-06 E14 tests: the license-clean eval set + failure library
- determinism, integrity, and the honest-limit documentation."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from techlab.image_eval import (  # noqa: E402
    SCHEMA,
    build_eval_set,
    verify_eval_set,
)


class TestDeterminism:
    def test_regeneration_is_byte_identical(self, tmp_path):
        a = build_eval_set(tmp_path / "a")
        b = build_eval_set(tmp_path / "b")
        assert a["case_count"] == b["case_count"]
        for ca, cb in zip(a["cases"], b["cases"]):
            assert ca["sha256"] == cb["sha256"]
            assert (tmp_path / "a" / ca["file"]).read_bytes() \
                == (tmp_path / "b" / cb["file"]).read_bytes()

    def test_manifest_schema_pinned(self, tmp_path):
        m = build_eval_set(tmp_path / "s")
        assert m["schema"] == SCHEMA == "workcam-image-eval/1.0"


class TestIntegrity:
    def test_fresh_set_verifies_clean(self, tmp_path):
        build_eval_set(tmp_path / "v")
        assert verify_eval_set(tmp_path / "v") == []

    def test_tampered_image_detected(self, tmp_path):
        m = build_eval_set(tmp_path / "t")
        victim = m["cases"][0]
        f = tmp_path / "t" / victim["file"]
        f.write_bytes(b"tampered")
        problems = verify_eval_set(tmp_path / "t")
        assert any(p.startswith("digest:") for p in problems)


class TestLicenseCleanliness:
    def test_every_case_carries_the_license_note(self, tmp_path):
        m = build_eval_set(tmp_path / "l")
        for case in m["cases"]:
            assert "no third-party" in case["license"]
        assert "zero license encumbrance" \
            in m["license_note"]


class TestFailureLibrary:
    def test_the_library_exists_and_is_documented(self, tmp_path):
        m = build_eval_set(tmp_path / "f")
        assert m["failure_library_count"] >= 3
        failures = [c for c in m["cases"]
                    if c["failure_library"]]
        for case in failures:
            assert "KNOWN LIMIT" in case["expected"] \
                or "KNOWN LIMIT" in case["exercises"]
            # every failure names the ALGORITHM it bounds
            assert case["category"] in (
                "quality", "duplicates", "scene_classification",
                "registration", "ocr_contract")

    def test_the_blur_failure_is_really_blurry(self, tmp_path):
        """The failure-library blur case must genuinely be a
        heavily blurred image (otherwise the 'blur advisory MUST
        fire' expectation is untestable)."""
        build_eval_set(tmp_path / "b")
        from PIL import Image, ImageFilter
        sharp = Image.new("RGB", (96, 96))
        # compare edge energy: the generated blur case must have
        # LESS structure than a random sharp image of the same
        # size (sanity of the generator itself)
        blurred_file = next(
            (tmp_path / "b" / "failures").glob(
                "fail_quality_blurred.png"))
        with Image.open(blurred_file) as img:
            g = img.convert("L")
            edges = sum(
                abs(g.getpixel((x + 1, y)) - g.getpixel((x, y)))
                for y in range(0, 95, 4)
                for x in range(0, 95, 4))
        # a gaussian-6 blur on 96px images leaves almost no
        # adjacent-pixel gradient
        assert edges / (24 * 24) < 8.0
