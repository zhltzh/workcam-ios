# Mac Integration Dashboard

Windows baseline `a5472f0` · WorkCamCore `0.4.0-rc4-candidate.1` · Mac KEY-03 `9c7cfd7` · generated 2026-11-29

## CaptureContext (capture-context/1)
- Interface: Swift struct CaptureContext + LocationSnapshotPolicy (WorkCamModels); 16 shared vectors test-vectors/capture/
- Mac side: Core/Storage/CaptureStore.swift in KEY-03: shutter freezes a versioned context (unsignedCaptureContext, outside the v1.1 DER payload - matches the C01 audit finding)
- Intake: **READY (Mac owns the reader; Windows vectors + validation gate apply)**
- Gaps:
  - Mac stores the context as unsigned today - the v2 CANDIDATE signs it; adoption of the v2 payload needs the joint protocol review
  - wire keys: verify Mac's Codable keys equal photo_id/capture_session_id/sample_time_trust/location.kind/reason at integration time

## Clock integrity (rollback/jump/restart)
- Interface: techlab/time_interval/clock_integrity.py (ClockTracker: MICRO_STEP/ROLLBACK/FORWARD_JUMP/DEGRADED, reanchor)
- Mac side: Core/TechLab/ClockObservation.swift (KEY-03): diagnostic flags wallClockRollback/wallClockJump/uptimeReset/sessionBoundary/timeZoneChanged, tolerance=2
- Intake: **ALIGNED (semantics match; the Swift ClockTracker port is the remaining seam)**
- Gaps:
  - tolerance 2s matches on both sides (verified); Mac is advisory-only diagnostics, Windows adds the degraded/reanchor state machine - feed Mac observations into the Windows model at integration, not the reverse
  - B04 restart rule: Mac sessionBoundary already prohibits uptime continuity across restarts - semantics agree

## Timezone/DST isolation
- Interface: WorkCamTime/TimezoneIsolation.swift
- Mac side: timeZoneChanged flag in ClockObservation + utcOffsetSeconds captured per shutter
- Intake: **READY**
- Gaps:
  - Mac captures offset/zone per observation; the Windows model adds elapsed-time immunity - adopt TimezoneIsolation for any UI ordering

## App Attest server endpoints
- Interface: /api/v1/attest/{key_hash}/challenge|complete|assertion|state (real HTTP, v16 migration); vocabulary CHECK-constrained to server_checks_passed
- Mac side: NOT_ATTESTED recorded honestly in KEY-03 report; client flow not wired (waiting for the server contract - this IS it)
- Intake: **READY (server contract live; client attestation stays DEVICE_PENDING)**
- Gaps:
  - Mac needs the triage cookbook (IS10): nonce = SHA-256(challenge||key_hash), single-use challenge, counter strictly monotone
  - cert-chain runs where the Apple root lives (Mac device pass) - the complete endpoint records which checks deferred

## Evidence protocol v2 CANDIDATE
- Interface: WorkCam-Sig-v2-CANDIDATE canonical grammar + cross-language signature vectors (Python-sign, OpenSSL-binary-verify, Swift byte-exact rebuild)
- Mac side: Mac pinned v1.1 DER behavior (unsignedCaptureContext noted outside it) - the C01 audit gap Mac itself flagged
- Intake: **REVIEW PACKAGE READY**
- Gaps:
  - promotion needs Mac + lead review (RC6 gate) - the vectors and coverage matrix are the review package
  - -0.0 grammar rule: Mac's float formatting must keep the sign (pinned by the serialization vectors)

## SyncCore (outbox/conflict/recovery)
- Interface: WorkCamSync: OutboxEngine, FieldDiff, ConflictResolution, SyncRecovery, SyncBookkeeping + the SDK doc
- Mac side: Core/Sync/SyncOutbox.swift + WorkCamAPI.swift exist on the Mac line
- Intake: **READY (components tested on the real Windows toolchain)**
- Gaps:
  - Mac's outbox predates the TM-04/06 engines - adopt WorkCamSync components rather than reimplementing (the task-sheet rule)
  - field-level diff + the four decisions are new surfaces for the Mac conflict UI

## W018 standalone verifier
- Interface: web_verifier.py (v1.x) + the v2 gateway lane (candidate labeled)
- Mac side: KEY-03 acceptance names independent W018 as pending
- Intake: **READY**
- Gaps:
  - v2-lane verification inside W018 rides the gateway (routing only; the candidate is clearly labeled in every output)

