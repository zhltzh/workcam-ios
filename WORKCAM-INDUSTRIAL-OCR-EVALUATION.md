# WORKCAM — Industrial OCR Evaluation (E queue)

TECHNICAL-BREAKTHROUGH-02's E queue — the nameplate OCR
pre-processing and parsing layer's final state. Every claim
below cites a REAL Windows execution at `b7ea573`
(IndustrialOCRTests 8/8).

## What existed (inherited)

- The OCRContract (the 9-test human-confirmation rules —
  the confidence-never-becomes-searchable red line).
- The v5 confirmed_text store (I05/I06) — the ONLY index
  gate; unconfirmed text never enters it.
- The OCRFieldType vocabulary (7 kinds, schema-CHECKed).

## What was added (IndustrialOCR.swift —
EXPERIMENT-CANDIDATE layer; the recognition itself is E14's
device-side source, XCODE_PENDING)

- E06/E07 the capture-quality assists: the
  Laplacian-variance blur score (the checkerboard leg pins
  the sharp/flat separation), the low-light fraction, the
  glare fraction — and the VERDICTS the UI shows as PROMPTS
  with concrete remedies (more light, tilt the camera, hold
  steadier). Never silent blocks.
- E04/E05 the enhancement candidates: the gamma lift and
  the percentile contrast stretch (their exact math
  documented — the gamma expectation the first draft
  miscomputed and the run corrected).
- E03 the perspective correction: the D-queue homography
  reused (the photographed nameplate's four corners to the
  axis-aligned rectangle — the corners round-trip exactly).
- E09-E12 the field parsers: the model (labeled prefix
  ONLY — an unlabeled plate invents NOTHING), the serial
  (the labeled forms accepted; the strong-unlabeled
  pattern only HINTED with the REQUIRES-confirmation note —
  never auto-filled, pinned by the test), the electrical
  families (230V/50Hz/6.3A/1.5kW), and E12's sanity
  verdicts (the 700V outlier flagged for the human).
- E13 the provenance: every FieldCandidate carries its
  source line + the confidence hint — the confirmation
  surface (the v5 store's gate) records exactly this.

## THE RED LINES (held, pinned)

- No fabricated recognition: nil IS the answer for an
  absent field; "just a pump" produces zero serials.
- Unconfirmed text never enters the index: the parsers
  produce CANDIDATES; the human confirms; the store gates.
- No real-sample accuracy claims: synthetic nameplates
  verify the algorithms; E15's real corpus evaluation is
  the review gate that precedes any product inclusion.

## The defects found on the way

- #50: the sanity check's plain Double() on a unit-stripped
  "6.3 A" failed on the trailing space and mis-flagged a
  SANE rating as an anomaly; the leading-number extraction
  is the robust form (found by the E11 leg).

## What REMAINS before product inclusion

- E14: the Apple Vision recognition source on device
  (XCODE_PENDING — the Vision framework does not exist on
  Windows; its output flows through THIS parsing layer).
- E15: the real nameplate corpus evaluation (the licensed
  sample set) — field accuracy/character error rates are
  honest ONLY over the real corpus; the synthetic legs
  verify the algorithms, never the accuracy claims.
- E01/E02's sample library: the nameplate corpus with the
  license inventory (the same gate as D02's photo set).
