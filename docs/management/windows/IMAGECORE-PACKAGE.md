# ImageCore — Delivery Record & Mac Intake (TM-06 E15)

Status: COMPLETE PACKAGING RECORD · 2026-11-29
The E-queue components were built and tested across TM-03/04/06;
this record names the module set, its seams and the evaluation
contract so Mac integrates WITHOUT reimplementation.

## The module map (all evidence cited)

| Component | Where | Tests | Role |
|---|---|---|---|
| EXIF orientations + upright mapping | `techlab/exif` + Swift `CameraIntrinsics` | exif-extremes 56 subset | all 8 orientations; upright pixel/dimension mapping; Apple-side capture feeds this |
| Thumbnail coordinates (E02) | `techlab/image_geometry/thumb_coords.py` + Swift parity via shared pins | 16 (twice) | original<->thumbnail normalized mapping; thumbnail_size mirrors PIL exactly (8 parametrized cases); the closing test FIXED the model (PIL box resample preserves normalized position - u'==u) |
| Watermark layout | `app/services/watermark_render.py` | watermark suites | templates, margins, logo, refusal rules |
| Annotations | `techlab/annotations` + Swift `Annotations.swift` | annotations 17 | 9 kinds, hit-testing, undo/redo, EXIF-upright + crop transforms |
| Quality advisories | `techlab/photo_quality` | photo_quality 15 subset | blur / exposure / contrast - advisory only, never deletion |
| Duplicate candidates | `techlab/photo_quality` (aHash/dHash) | hash cases | SHA-256 exact + perceptual near-dupes; never auto-delete |
| Registration PoC (E06/E07) | `techlab/registration` | 19 | FFT phase correlation + overlap NCC; named refusals (low sharpness/low NCC); CANDIDATE |
| Manual align (E08) | Swift `CompareReference.swift` | CompareLogic 9 | proposal-pending-accept session; reject leaves unaligned |
| OCR contract (E09) | Swift `OCRReference.swift` + python parity | OCR 9 + parity 11 | candidates, closed taxonomy, human-confirmation machine, isSearchable gate |
| OCR samples (E05 materials) | `test-vectors/ocr/` (108 images) | generator tests | deterministic, fully synthetic, zero scraped content |
| Nameplate fields (E10) | the OCR taxonomy + sample manifest | taxonomy tests | the extraction RULES ride the closed taxonomy; recognition accuracy = Mac device pass |
| Photo-text index (E11) | `techlab/photo_text_index/index.py` | 16 (twice) | the B08 ingest gate made structural; exact/prefix/field search |
| Scene classification (E12) | `techlab/scene_classification/heuristics.py` | 13 (twice) | CANDIDATE: explainable edge/warm/entropy heuristics; advisory top-2 only; no accuracy claims |
| Redaction (E13) | `app/services/*privacy*` | privacy 9 | derivative-only; originals byte-intact (fault-injection proven) |
| Evaluation set (E14) | `techlab/image_eval/eval_set.py` | 7 (twice) | license-clean (100% generated-in-process), deterministic, integrity-verifiable, with a 4-case FAILURE LIBRARY documenting each algorithm's known limits |

## Mac intake rules

1. **Adopt, don't reimplement**: the Swift-side components
   (CameraIntrinsics/Annotations/OCRReference/
   CompareReference) are compiled and tested on the real Windows
   toolchain - 288-suite green. The Python-side components have
   their own suites; wherever a component exists on both sides
   (thumbnail coords, OCR normalization), a shared-vector or
   real-PIL closing test pins the two together.
2. **The recognition boundary**: OCR *recognition* (Vision) and
   real-photo accuracy for quality/duplicates/registration/
   scene-classification are DEVICE-side. Windows delivers the
   contracts, synthetic eval material and the harness; the
   device pass reports the numbers.
3. **The advisory discipline**: every "smart" output in this core
   is a candidate: quality advisories label, duplicate candidates
   suggest, registration proposes (never applies), OCR needs
   human confirmation, scene classification returns an advisory
   top-2. No result auto-deletes, auto-labels or auto-declares
   anything.
4. **Candidates stay candidates**: registration + scene
   classification are EXPERIMENTAL (the research doc explains
   why third-party taggers were rejected on license grounds);
   promotion is a product review with real-photo evaluation on
   the E14 set first.
