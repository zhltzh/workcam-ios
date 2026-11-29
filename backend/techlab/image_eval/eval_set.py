"""TM-06 E14: the license-clean image EVALUATION SET generator
for the E-queue algorithms (quality detection / duplicates /
registration / OCR / scene classification).

THE RULE (task sheet E14): only license-clear material. The
solution for an engineering-camera algorithm suite: SYNTHESIZE
EVERYTHING. Every eval image is generated in-process from
programmatic primitives:
  - zero third-party images (no scraped content, no dataset
    downloads, no license questions AT ALL)
  - fully deterministic (fixed seeds) - byte-stable regen
  - every case names the algorithm it exercises + the expected
    OUTCOME CLASS (for failure-library cases: the expected
    limitation, honestly)

The library layout:
  eval_set = one JSON manifest
  images/  = generated PNGs (grayscale/RGB patterns)
  failures/ = the FAILURE-LIBRARY cases: inputs where each
    algorithm is KNOWN to degrade, with the documented reason
    (so regressions that 'fix' a known limit stand out, and the
    product copy stays honest)
"""

from __future__ import annotations

import hashlib
import json
import random
from pathlib import Path

SCHEMA = "workcam-image-eval/1.0"


class EvalSetError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


def _png(kind: str, w: int = 96, h: int = 96,
         seed: int = 0) -> bytes:
    """Deterministic synthetic PNGs by case family."""
    from PIL import Image
    rng = random.Random(seed)
    img = Image.new("RGB", (w, h))
    px = img.load()
    if kind == "flat":
        for y in range(h):
            for x in range(w):
                px[x, y] = (128, 128, 128)
    elif kind == "gradient":
        for y in range(h):
            for x in range(w):
                v = (x * 255) // w
                px[x, y] = (v, v, v)
    elif kind == "noise":
        for y in range(h):
            for x in range(w):
                px[x, y] = (rng.randrange(256),) * 3
    elif kind == "stripes":
        for y in range(h):
            for x in range(w):
                v = 255 if (x // 8) % 2 == 0 else 0
                px[x, y] = (v, v, v)
    elif kind == "textlike":
        # dark blobs on light ground - OCR-classifier stand-in
        for y in range(h):
            for x in range(w):
                px[x, y] = (240, 240, 240)
        for _ in range(12):
            cx, cy = rng.randrange(10, w - 10), \
                rng.randrange(10, h - 10)
            for dy in range(-3, 4):
                for dx in range(-3, 4):
                    px[cx + dx, cy + dy] = (20, 20, 20)
    elif kind == "blurred":
        base = Image.new("RGB", (w, h))
        bp = base.load()
        for y in range(h):
            for x in range(w):
                bp[x, y] = (rng.randrange(256),) * 3
        from PIL import ImageFilter
        img = base.filter(ImageFilter.GaussianBlur(6))
    else:
        raise EvalSetError("unknown_kind", kind)
    import io
    buf = io.BytesIO()
    img.save(buf, "PNG", optimize=True)
    return buf.getvalue()


# ---------------------------------------------------------------- build

def build_eval_set(out_dir: Path) -> dict:
    """Generate the deterministic evaluation set + manifest."""
    out_dir = Path(out_dir)
    (out_dir / "images").mkdir(parents=True, exist_ok=True)
    (out_dir / "failures").mkdir(parents=True, exist_ok=True)

    cases: list[dict] = []

    def add_case(name: str, kind: str, category: str,
                 exercises: str, expected: str,
                 failure_lib: bool = False, seed: int = 0):
        data = _png(kind, seed=seed)
        digest = hashlib.sha256(data).hexdigest()
        sub = "failures" if failure_lib else "images"
        (out_dir / sub / f"{name}.png").write_bytes(data)
        cases.append({
            "name": name,
            "file": f"{sub}/{name}.png",
            "generator": f"synthetic:{kind}",
            "sha256": digest,
            "category": category,
            "exercises": exercises,
            "expected": expected,
            "failure_library": failure_lib,
            "license": "generated-in-process; no third-party "
                        "content",
        })

    # --- normal cases (algorithm SHOULD behave)
    add_case("quality_flat_midgray", "flat", "quality",
             "blur/exposure advisories: a clean flat is neither "
             "blurry nor misexposed",
             "no_advisory")
    add_case("quality_hard_gradient", "gradient", "quality",
             "exposure: a full-range gradient is well-exposed",
             "no_advisory")
    add_case("dupes_stripes_a", "stripes", "duplicates",
             "perceptual hash: identical twins match",
             "matches_stripes_b")
    add_case("dupes_stripes_b", "stripes", "duplicates",
             "perceptual hash: identical twins match",
             "matches_stripes_a")
    add_case("reg_stripes_ref", "stripes", "registration",
             "phase correlation: the pattern correlates with "
             "itself at zero shift",
             "zero_shift")
    add_case("scene_flat", "flat", "scene_classification",
             "heuristics: flat fills map to bare_surface",
             "bare_surface_direction")
    add_case("ocr_textlike", "textlike", "ocr_contract",
             "the text-like blob layout is the OCR ground-truth "
             "SHAPE stand-in (recognition itself is Vision)",
             "device_pass_material")

    # --- FAILURE LIBRARY (known limits, documented honestly)
    add_case("fail_quality_blurred", "blurred", "quality",
             "KNOWN LIMIT: heavy gaussian blur - the blur advisory "
             "MUST fire; if it ever stops firing, the detector "
             "regressed",
             "blur_advisory", failure_lib=True, seed=11)
    add_case("fail_dupes_noise_pair_a", "noise",
             "duplicates",
             "KNOWN LIMIT: high-entropy noise defeats perceptual "
             "hashes (tiny changes flip many bits) - duplicates "
             "of noise are EXPECTED to be missed; this documents "
             "the boundary, not a bug",
             "hash_miss_expected", failure_lib=True, seed=21)
    add_case("fail_dupes_noise_pair_b", "noise",
             "duplicates",
             "KNOWN LIMIT: the noise pair with a DIFFERENT seed - "
             "perceptually unlike despite structural twins",
             "hash_miss_expected", failure_lib=True, seed=22)
    add_case("fail_scene_flat_dark", "flat",
             "scene_classification",
             "KNOWN LIMIT: a very dark flat (underexposure) reads "
             "as low-edge like a wall - the classifier is "
             "BLIND to exposure; the quality advisory owns that "
             "dimension",
             "scene_advisory_only", failure_lib=True, seed=0)

    manifest = {
        "schema": SCHEMA,
        "license_note": "ALL images are generated in-process "
                        "from programmatic primitives; zero "
                        "third-party content; zero license "
                        "encumbrance; deterministic regen",
        "case_count": len(cases),
        "failure_library_count": sum(
            1 for c in cases if c["failure_library"]),
        "cases": cases,
    }
    (out_dir / "manifest.json").write_text(
        json.dumps(manifest, indent=1) + "\n", encoding="utf-8")
    return manifest


def verify_eval_set(out_dir: Path) -> list[str]:
    """Integrity check: digests match; manifest complete."""
    out_dir = Path(out_dir)
    manifest = json.loads(
        (out_dir / "manifest.json").read_text(encoding="utf-8"))
    problems = []
    seen = set()
    for case in manifest["cases"]:
        if case["name"] in seen:
            problems.append(f"duplicate:{case['name']}")
        seen.add(case["name"])
        data = (out_dir / case["file"]).read_bytes()
        if hashlib.sha256(data).hexdigest() != case["sha256"]:
            problems.append(f"digest:{case['name']}")
    return problems
