# TimeLocationCore — Packaging Record & Mac Intake (FINAL C09/C10)

Status: COMPLETE PACKAGING RECORD · 2026-11-29
The components were built and tested across TM-05/TM-06; this
record names the module set, its seams and the acceptance
template so Mac integrates WITHOUT reimplementation.

## C09 — The module set (all on the real Windows toolchain)

| Component | Where | Tests | Role |
|---|---|---|---|
| CaptureContext (capture-context/1) | `WorkCamModels/CaptureContext.swift` + `techlab/capture` | 10 Swift + 3 vector + 7 parity | the versioned shutter snapshot: photo id, session, device-claimed time + trust label, location present\|missing-with-reason; unknown schemas parse-but-refuse-signing |
| Snapshot freshness | `WorkCamModels/LocationSnapshot.swift` | vector ladder + burst monotone | fixTime vs shutter age: fresh≤15s / acceptable≤60s (labeled) / stale; future/absent fix = unknown_age; ADVISORY ONLY |
| Time uncertainty | `techlab/time_interval/interval.py` | 16 | NTP-symmetric RTT math; receipts are INTERVALS; offline drift widening (50ppm, justified); no-anchor = unverified-infinite |
| Clock integrity | `techlab/time_interval/clock_integrity.py` | 14 | monotonic lattice; rollback/jump named; degraded wall is SILENT until explicit re-anchor |
| Timezone/DST isolation | `WorkCamTime/TimezoneIsolation.swift` | 8 | instants are the only comparison currency; annotations carry the change |
| Jump/speed advisories | `techlab/time_interval/location_jumps.py` | 13 | haversine + walk/vehicle/implausible verdicts; dt≤0 never guessed |
| Shared vectors | `test-vectors/capture/` (16) + `test-vectors/serialization/` (24) | dual-language consumption | the cross-language contract |

**Cross-language vectors**: the capture vectors run in BOTH the
Python parity suite and the Swift suite (copied resource). The
serialization vectors pin the float grammar (incl. -0.0 sign
preservation — a port that collapses it fails against history).

**Device experiment import**: the calibration CSV template
(`techlab/calibration/stats.py::experiment_template`) is the
pattern; a location-experiment import rides the same strict-schema
discipline when Mac supplies real session data.

## C10 — KEY-03+ intake contract

Mac's `ClockObservation.swift` (branch
`codex/workcam-mac-key-03` @ 9c7cfd7) was audited in IS12:

1. **Semantics match**: Mac's `tolerance = 2` equals ours; Mac's
   `sessionBoundary` == our B04 restart rule (uptime continuity
   prohibited across restarts); Mac's flags
   (`wallClockRollback`, `wallClockJump`, `uptimeReset`,
   `timeZoneChanged`) are advisory like ours.
2. **Integration direction**: feed Mac's observations INTO the
   Windows state machine (ClockTracker adds the
   degraded/re-anchor lifecycle Mac lacks) — never the reverse.
3. **CaptureContext**: Mac's `unsignedCaptureContext` placement
   matches the C01 audit exactly; the v2 candidate (see the B10
   review package) signs what Mac stores unsigned. Mac adopts the
   payload AFTER the joint review.
4. **Wire keys**: verify Mac's Codable keys equal
   `photo_id` / `capture_session_id` / `sample_time_trust` /
   `location.kind` / `location.reason` at integration time
   (16 shared vectors are the check).

## Device acceptance template (the real-device checklist)

- [ ] Capture 50+ photos across: clear sky / indoor / basement
- [ ] For each: CaptureContext persisted with location state
      (present-with-source+fix_time OR missing-with-reason)
- [ ] Burst session: 5 rapid shots share session id; snapshot
      ages monotonically (fresh→acceptable at most)
- [ ] Clock: airplane-mode off/on (rollback immunity), timezone
      crossing (ordering unchanged), 24h offline then sync
- [ ] Export the session CSV; `evaluate_snapshot` +
      `advise_burst` reproduce the on-device labels
- [ ] HONESTY: freshness/plausibility outputs are ADVISORY -
      they never delete, rewrite, or upgrade evidence
