# TM-06 A08: Signature Coverage Matrix (v1 / v1.1 / v2-candidate)

Status: COMPLETE · 2026-11-29 · executable evidence: the C01 audit
suite (16), the v2 candidate suite (34), the gateway suite (10).

## The matrix (what each protocol's SIGNATURE actually binds)

| Claim field | v1.0 | v1.1 | v2 CANDIDATE | Proof |
|---|---|---|---|---|
| version / domain separator | ✓ | ✓ | ✓ (distinct "CANDIDATE" line) | tamper tests per suite |
| record_id | ✓ | ✓ | ✓ | C01 + v2 suites |
| sequence_number (chain) | ✓ | ✓ | ✓ | both |
| previous_record_hash (chain) | ✓ | ✓ | ✓ | both |
| photo_hash (content binding) | ✓ | ✓ | ✓ | both |
| capture_timestamp (device-claimed) | ✓ | ✓ | ✓ | both |
| device_reported_time | ✓ | ✓ | ✓ | C01 |
| device_id | ✓ | ✓ | ✓ | both |
| location lat/lon/acc/alt | ✓ (v1 grammar) | ✓ (canonical float grammar) | ✓ (same grammar) | both |
| **gps source** | ✗ | ✗ | **✓ location_source** | v2 suite: `present_location_requires_source` |
| **fix time (snapshot age provable)** | ✗ | ✗ | **✓ fix_time** | v2 suite: `present_location_requires_fix_time` |
| **missing-location reason** | ✗ (absence unsigned) | ✗ | **✓ missing_reason** | v2 suite: `missing_location_requires_reason` |
| **time trust label (device_claimed)** | ✗ (implicit) | ✗ (implicit) | **✓ sample_time_trust** | v2 suite |
| **capture session (burst isolation)** | ✗ | ✗ | **✓ capture_session_id** | v2 suite |
| signature / public_key (material) | ✗ (out of payload, by design) | ✗ | ✗ | C01 audit |

## Version routing (the gateway, A06/A07)

- v1 / v1.1 → the EXISTING trusted verifiers; historical payloads
  byte-exact, exportable (b64 + sha256), never rewritten.
- v2 CANDIDATE → the candidate lane; every output labeled
  `candidate: true`; promotion requires Mac + lead review.
- Unknown (e.g. a future v9) → parses as data, REFUSED for
  signing by name.

## Known limits (honest, from the C01 audit + v2 work)

1. Public-key swap detection remains INDIRECT (signed chain seq/
   prev-hash + key registry) in all versions — by design.
2. Both v1.1 timestamps stay DEVICE-CLAIMED in v2; the signature
   proves consistency, never truth (server anchoring is the
   separate B-queue claim).
3. v2 covers the CAPTURE context; annotation/measurement/
   derivative relations (A09) are the next substrate.
