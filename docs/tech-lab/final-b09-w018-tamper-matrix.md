# FINAL B09 — W018 Per-Field Tamper Matrix (the unified view)

2026-11-29 · one W018-facing document assembling every
per-field tamper proof across the protocols, so the independent
verifier's coverage is auditable at a glance.

## v1/v1.1 (stable — the W018 verification surface today)

Every canonical field is tamper-proven by executable suites:

| Field | Tampered → bytes change | Suite |
|---|---|---|
| version / domain | ✓ | C01 audit (16) |
| record_id | ✓ (newline injection also refused) | C01 |
| sequence_number | ✓ | C01 |
| previous_record_hash | ✓ | C01 |
| photo_hash | ✓ | C01 |
| capture_timestamp | ✓ | C01 |
| device_reported_time | ✓ | C01 |
| device_id | ✓ | C01 |
| location (lat/lon/acc/alt) | ✓ | C01 |
| signature / public_key | ✗ OUT of payload (by design — detection indirect: signed chain + key registry) | C01 (the audit records the dependency honestly) |

## v2 CANDIDATE (the lane W018 reaches via the gateway)

All 19 FIELD_ORDER_V2 entries proven at TWO levels:

1. **Canonical-bytes level**: `test_tm06_evidence_v2_candidate.py`
   — legal mutation changes the bytes; illegal mutation is a
   named refusal; both prove coverage.
2. **Real-signature level**: `test_tm06_is02_cross_language_sig.py`
   + `test_final_b02_reverse_sign.py` — tampering latitude /
   capture_session / missing_reason breaks the actual ECDSA
   verification (Python AND OpenSSL-binary arms).

The v2 additions and their proof homes:
location_source, fix_time, missing_reason, sample_time_trust,
capture_session_id — all in the v2 suite + cross-language vectors.

## Serialization edge cases (the grammar behind every field)

`test_tm06_a04_a05_serialization.py` (30 tests) + 24 shared
vectors: Unicode (CJK/emoji/combining/RTL), floats (10-sig-digit
rounding, -0.0 sign, 1e16), null vs empty-string, ISO-8601 forms,
field order — hashlib == OpenSSL-binary digests over the same
bytes, re-proven per run.

## Chain/merkle tamper surface

`test_tm06_a10_a11_merkle.py` (14): tampered leaf / wrong leaf
NEVER verify; missing records = named refusals; checkpoint root
recomputation over ordered digests.

## W018 integration statement

- v1/v1.1 payloads: W018 verifies through the EXISTING trusted
  service (unchanged); the table above is its coverage receipt.
- v2 payloads: W018 routes via the gateway (domain-line sniff);
  every output labeled CANDIDATE; verification of the candidate
  lane = the byte-contract + the signature arms above.
- Unknown versions: parse-as-data, refused-for-verification by
  name (gateway suite) — W018 never guesses.
