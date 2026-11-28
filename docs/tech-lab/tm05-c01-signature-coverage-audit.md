# TM-05 C01: Signature Payload Coverage Audit

Status: AUDIT COMPLETE · 2026-11-28 · executable evidence:
`backend/tests/test_techlab/test_tm05_c01_sig_coverage.py` (16 passed)

## What the signature actually covers (proven by bytes)

`canonical_payload()` (app/services/serialization.py) is the signed
byte string. FIELD_ORDER is the coverage list, tamper-tested one
field at a time — tampering ANY of these changes the signed bytes:

| Field | Notes |
|---|---|
| version | domain-separated (v1 "WorkCam-Sig-v1" / v1.1 "WorkCam-Sig-v1.1") |
| record_id | newline-injection refused |
| sequence_number | chain integrity |
| previous_record_hash | chain integrity |
| photo_hash | **photo content is bound to the signature** |
| capture_timestamp | signed, but device-claimed (see gaps) |
| device_reported_time | signed, device-claimed |
| device_id | signed |
| location | lat/lon/accuracy/altitude (v1.1 canonical float format) |

## What it deliberately does NOT cover (proven)

- `signature` (self-evidently) and `public_key` — the key is
  verification MATERIAL, not a signed claim. A swap attack replaces
  key+signature together; detection relies on the signed record
  CHAIN (seq/prev-hash) + the key REGISTRY (W009). The audit
  records this dependency instead of claiming coverage.

## Gaps found → routed to the C04 protocol candidate

1. **GPS source / fix time are not signed**: LocationData has no
   source or fixTime fields, so the C03 freshness claim is NOT
   signature-covered in v1.1. The new-protocol candidate must either
   sign them or keep them explicitly outside (untrusted-metadata).
2. **Both timestamps are device-claimed**: the signature proves
   CONSISTENCY, never truth. Server anchoring stays a separate,
   separately-verified claim (C06) — the watermark/verify views
   must keep the two distinctions visible.
3. No newline smuggling: covered by existing validators, re-proven
   by the audit suite.

## Honesty statement

This audit describes the v1.0/v1.1 payload exactly as implemented.
Historical evidence signed under it remains valid and UNMODIFIED.
The C04 candidate extends coverage; it never rewrites history.
