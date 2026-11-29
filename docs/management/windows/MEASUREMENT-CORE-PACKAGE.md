# MeasurementCore — Packaging Record & Mac Intake (FINAL E10)

Status: COMPLETE PACKAGING RECORD · 2026-11-29

## The module set

| Component | Where | Tests | Role |
|---|---|---|---|
| Geometry core | `WorkCamGeometry` (5 files) + `techlab/geometry` | golden vectors (Swift + Python via tm88) | 3D distance, horizontal/vertical, angles, slopes, plumb, polygon area (concave/self-intersecting/3D), plane fit (RANSAC), volumes (EXPERIMENTAL labels), error propagation |
| Golden vectors | `test-vectors/geometry/` | 34 cases, dual-language | the fixed math contract |
| Calibration statistics | `techlab/calibration/stats.py` | 15 (twice) | per-mode bias/RMSE/repeatability/robust-sigma/outliers-reported/CI95 + condition cutouts + auto report |
| CSV import | `parse_rows` (strict schema) | import cases | exact header, closed mode vocabulary, finite values, positive distances, named refusals |
| Experiment template | `experiment_template()` | template = schema | mode,target_id,distance_m,measured_m,material,lighting,session_id |

## Known open surface (honest)

- Matrix ops + unit-conversion helpers beyond the vector-proven
  set: NOT in the delivery (never fabricated).
- Voxel downsampling + spatial index: filtering exists (TM21);
  the index candidates remain not-started.
- Wall/floor flatness experiment: NOT STARTED (recorded in the
  capability registry as part of the advanced-volume EXPERIMENTAL
  surface). No code pretends otherwise.

## Mac intake

1. **Adopt, don't port**: the geometry functions are cross-checked
   against shared golden vectors — a Mac-side reimplementation
   must run the SAME vectors and pass byte-identically.
2. **Calibration flow**: Mac device sessions export the CSV
   (template above) → `analyze(rows)` + `render_report(analysis)`
   produce the per-mode report. The three Apple depth modes are
   SEPARATE populations — never merged.
3. **Accuracy discipline** (the standing rule): SYNTHETIC rows
   prove the math only. Until real Mac-captured calibration data
   exists, NO cm-level (or any) accuracy number may appear in any
   product surface. The report's honesty section states this on
   every render.
4. **Small-sample flag**: <30 rows per mode fires the warning;
   device passes should collect enough rows to clear it before
   quoting anything.
