"""TM-06 E12: scene-classification heuristic PROTOTYPE
(isolated techlab candidate - see the research doc).

Three hand-crafted feature families over a small grayscale
thumbnail (all features are explainable and threshold-tunable):

  edge_density    - gradient energy: structured scenes (pipes,
                     equipment) > flat surfaces (bare walls)
  warm_metal_ratio - share of pixels in the warm/metallic hue
                     band: nameplates/equipment rise
  texture_entropy  - gray-level entropy: bare concrete/drywall
                     low; cluttered interiors high

The classifier returns ADVISORY category scores with an explicit
OTHER bucket. It never labels a photo outright: the caller
surfaces the top-2 for human confirmation (the E08 discipline).
All thresholds are named constants - tunable by product review.
"""

from __future__ import annotations

import math
from dataclasses import dataclass

CATEGORIES = ("equipment", "piping", "bare_surface",
              "cluttered_interior", "other")


class SceneError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


@dataclass(frozen=True)
class SceneFeatures:
    edge_density: float
    warm_metal_ratio: float
    texture_entropy: float


@dataclass(frozen=True)
class SceneScores:
    category: str          # the top advisory bucket
    second: str            # the runner-up (for human confirm UI)
    scores: dict
    advisory_only: str = (
        "advisory - human confirmation required; never a label")


def extract_features(gray) -> SceneFeatures:
    """gray: a 2D list-of-lists of luminance 0..255 (the caller
    downscales - the caller owns the EXIF-upright + resize)."""
    if not gray or not gray[0]:
        raise SceneError("empty_image")
    h = len(gray)
    w = len(gray[0])
    if h < 8 or w < 8:
        raise SceneError("too_small", f"{w}x{h} < 8x8")

    # --- edge density: mean absolute gradient magnitude
    total = 0.0
    count = 0
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            gx = abs(gray[y][x + 1] - gray[y][x - 1])
            gy = abs(gray[y + 1][x] - gray[y - 1][x])
            total += gx + gy
            count += 1
    edge_density = total / max(count, 1)

    # --- warm/metal hue share over the same grid
    warm = 0
    pixels = 0
    for row in gray:
        for v in row:
            pixels += 1
            # a crude warm/metallic band: mid-tones with a
            # warm bias approximated on luminance as 90..200
            # (the product's hue work needs RGB input; the
            # prototype pins the MECHANISM on gray)
            if 90 <= v <= 200:
                warm += 1
    warm_ratio = warm / pixels

    # --- texture entropy over a 16-bin histogram
    hist = [0] * 16
    for row in gray:
        for v in row:
            hist[min(15, v // 16)] += 1
    n = sum(hist)
    entropy = 0.0
    for c in hist:
        if c:
            p = c / n
            entropy -= p * math.log2(p)

    return SceneFeatures(edge_density=edge_density,
                         warm_metal_ratio=warm_ratio,
                         texture_entropy=entropy)


# named, tunable thresholds (product review owns the numbers)
EDGE_HIGH = 12.0        # structured scene threshold
ENTROPY_LOW = 3.2       # bare-surface ceiling
ENTROPY_HIGH = 4.4      # cluttered-interior floor
WARM_HIGH = 0.62        # metal-band share


def classify(features: SceneFeatures) -> SceneScores:
    """Advisory scoring - deterministic, explainable, tunable."""
    scores = {
        "bare_surface": 0.0,
        "cluttered_interior": 0.0,
        "piping": 0.0,
        "equipment": 0.0,
        "other": 0.0,
    }
    # directional rules (each contributes an explainable weight)
    if features.edge_density < EDGE_HIGH:
        scores["bare_surface"] += 2
    else:
        if features.texture_entropy < ENTROPY_LOW:
            scores["piping"] += 2      # long structured lines
        else:
            scores["cluttered_interior"] += 2
    if features.warm_metal_ratio > WARM_HIGH \
            and features.edge_density >= EDGE_HIGH:
        scores["equipment"] += 2
    if features.edge_density >= EDGE_HIGH \
            and features.texture_entropy >= ENTROPY_LOW:
        scores["piping"] += 1
        scores["equipment"] += 1

    ranked = sorted(scores.items(), key=lambda kv: (-kv[1],
                                                     kv[0]))
    if ranked[0][1] == 0:
        return SceneScores(category="other", second="other",
                           scores=scores)
    return SceneScores(category=ranked[0][0],
                       second=ranked[1][0], scores=scores)
