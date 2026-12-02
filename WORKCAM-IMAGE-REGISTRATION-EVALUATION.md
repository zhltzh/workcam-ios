# WORKCAM — Image Registration Evaluation (D queue)

TECHNICAL-BREAKTHROUGH-02's D queue — the remediation
photo-alignment research's final state. Every claim below
cites a REAL Windows execution at `b7ea573`
(ImageRegistrationTests 7/7).

## What existed (inherited)

CompareReference's manual alignment session only — the
proposal/accept/reject/revert dx/dy model (the UI surface).
ZERO automatic matching existed.

## What was added (ImageRegistration.swift — pure math,
EXPERIMENT-ISOLATED, never auto-included in first release)

- D03 the FAST-9-style corner detector (the 16-point circle,
  the compass shortcut, score-ranked non-max suppression,
  the RAW-count signal for D12's low-texture refusal).
- D04 the 256-bit BRIEF-style descriptor (deterministic
  seeded pairs, 3x3-smoothed comparisons).
- D05/D06 the matching gates — Lowe's ratio 0.8 (the
  ambiguous corner REFUSES) + the mutual-best check.
- D07/D08 the seeded RANSAC affine (three-sample
  hypotheses, consensus refit); D09 the 4-point DLT
  homography; D11 the mean/variance illumination
  normalization; D13 the QUALITY GATE (minimum inliers, the
  50% consensus floor, the 1.5px residual bar, the spread
  check — each threshold's rationale is the refusal's
  reason string the UI shows).

## THE RED LINES (held, pinned by tests)

- NO unclear-license dependencies: everything
  self-implemented (the textbook forms; zero imported code).
- NEVER force-align: the gate's nil IS the output; the
  degenerate legs refuse with the named reasons.
- NEVER touch the original: the pipeline produces transform
  parameters + derived data; the original-bytes-untouched
  leg proves it with pixel equality.
- D12's low-texture refusal at the pipeline level: a blank
  scene's rawCount is 0.

## The evaluation verdict

The D05 pipeline leg: a 160px synthetic workbench scene, a
planted (+6, +4) translation — detection → ratio+mutual
gates → RANSAC recovers the shift to sub-pixel → the quality
gate ACCEPTS. The homography's corners round-trip exactly.

**ALGORITHM-VERIFIED over synthetic scenes. NOT the product
surface** — the manual alignment session stays the user's
tool until this clears the real-sample evaluation:

## What REMAINS before any product inclusion (the honest list)

- D02/D15's REAL-sample evaluation: a licensed photo set
  with known transforms (planar AND non-planar scenes per
  the task sheet) — the license inventory is the first
  gate; nothing ships from synthetic-only evidence.
- The perspective-variation candidate (D10) beyond the
  corner round-trip: the warp/crop derivative's quality
  assessment over the real samples.
- The illumination-localization candidate (beyond the
  global D11 normalization) if the real samples show the
  global form is insufficient.
- The defects found on the way (recorded): #48 the
  descriptor's border guard was ±8 while the seeded pairs
  reach ±21 (an index-out-of-range crash on the first run —
  the margin is ±23); #49 the mutual-check draft compared
  incompatible values (the compile refused it).

## The verification state distinction (the report's mandate)

- Already solved: the full algorithm chain over synthetic
  scenes, Windows-real-executed.
- Algorithm-verified only: everything above.
- Source-only: the D14 manual-adjust derivative surface
  (the CompareReference extension) — the design exists on
  the inherited manual session; the derivative renderer
  joins it after the real-sample evaluation.
- Device-dependent: nothing in this queue requires the
  device for the ALGORITHMS; the real-photo corpus
  evaluation requires the licensed samples (the D02 gate),
  not the hardware.
- Experimental (stays out of first release): the whole
  automatic-alignment chain until D15's real evaluation
  clears the quality bar.
