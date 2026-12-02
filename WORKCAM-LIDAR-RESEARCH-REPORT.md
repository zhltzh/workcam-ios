# WORKCAM — LiDAR Research Report (B queue)

TECHNICAL-BREAKTHROUGH-02's B queue — the measurement
uncertainty layer's final state. Every claim below cites a
REAL Windows execution at `b7ea573` (LidarErrorModelTests 14/14,
LidarEvaluationTests 6/6 — Swift 473/0's constituents).

## What existed (inherited, fixed SHA `1cf2c63`)

The MeasurementCore math: distance/height/angle/slope
(WorkCamGeometry/Measurement.swift), polygon area +
extrusion/bounding-box/cylinder volume (AreaVolume.swift),
LSQ/PCA/RANSAC plane fitting with residualRMS/maxResidual
(PlaneFitting.swift), the CalibrationProfile sigma hook +
the per-assessment quality report (Quality.swift). All
algorithm-verified; none re-done (the queue's
no-reimplementation rule).

## The real gap this round closed

The layer the math sat ON was missing: where SIGMA comes
from, how it propagates, when estimates degenerate, and how
a real device's calibration enters.

## What was added (LidarErrorModels.swift + LidarEvaluation.swift)

- B02 the depth error source taxonomy — 5 sources, each
  with its applicability statement IN THE TYPE (the
  speckle's ToF assumption, the mixed-pixel outlier nature,
  the smoothing latency that is SMOOTHED-MODE-ONLY).
- B03 the per-mode range sigma curves — raycast (fused
  systematic + mild growth), sceneDepth (speckle ~ r² +
  quantization floor), smoothedSceneDepth (the 40%
  candidate shrink). THE RED LINE: the three modes stay
  DISTINCT everywhere — no blended number exists; the
  near-range crossings are a documented model fact.
- B04 the incidence-angle model — Lambertian 1/cos with the
  80-degree VOID: past applicability the answer is nil,
  NEVER an extrapolated sigma (a dropout is a missing
  reading, not a big one).
- B13-B16 the propagation — distance quadrature, height
  (vertical-fraction), the angle delta-method with the
  near-zero-baseline void, the general polygon area sigma
  (shoelace partials).
- B10/B12 the robustness — the MAD fence (the zero-MAD
  degenerate refuses) and the plane degeneracy verdicts
  (tooFewPoints / collinear / extentBelowSigma).
- B08/B09/B17/B18 the fusion + stability candidates — the
  motion-aware median, the cross-mode inverse-variance fuse
  (with the independence applicability written in), the
  flatness noise-vs-deformation boundary, the 1/√N
  repeat-measurement convergence.
- B19/B20 the calibration framework — the CSV protocol
  (the header IS the contract) + the three-mode-INDEPENDENT
  evaluation (mode contamination refuses; the bias/sigma/
  curve statistics; the half-normal recovery of a planted
  sigma curve over synthetic data; the syntheticInput
  disclaimer riding every report).

## Verification state

ALGORITHM-VERIFIED over synthetic inputs (REAL Windows
execution). NOT in the product surface — the measurement
UI's quality display consumes the inherited
MeasurementQualityReport; the new layer enters when the
device calibration (B19's CSV, DEVICE_PENDING) replaces the
candidate coefficients. NO mm/cm precision claim exists
anywhere: the coefficients are CANDIDATE defaults, the
CalibrationProfile is the ONLY entry for a real calibration.

## The honest limitations

- The candidate coefficients are sensor-family physics, not
  device facts; a real calibration is the only path to
  device numbers (B19's protocol + the device gate).
- The flatness classifier's boundary (sub-sigma residual =
  "flat within noise") is a candidate threshold; the real
  evaluation tunes it.
- The first B17 draft's "bowl" was accidentally co-planar
  and the residual probe said so — the 2D-grid form is the
  true non-plane sample; the tests document the trap.
- One Windows-XCTest runner flake (an Access violation
  inside HundredKRecordTests on one full run; isolated and
  immediate reruns green) — recorded, not hidden.
