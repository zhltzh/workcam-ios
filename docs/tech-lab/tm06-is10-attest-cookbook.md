# App Attest Mac Integration Cookbook (TM-06 IS10)

For Mac KEY-04+ / device integration. The server contract is LIVE
(`/api/v1/attest/*`, v16 migration, checked by the OpenAPI gate at
79 paths). Everything below was verified by the real-HTTP suite
(`backend/tests/test_app_attest_http.py`, 11 tests, run twice).

## The four endpoints

| Endpoint | Purpose | Key rules |
|---|---|---|
| `POST /api/v1/attest/{key_hash}/challenge` | issue a single-use attestation challenge | `key_hash` = 64 lowercase hex (= the SHA-256 your key id must match); response carries `challenge_b64` (32 bytes hex), `expires_in_seconds` (300), `environment` |
| `POST /api/v1/attest/{key_hash}/complete` | consume the challenge, run the server-checkable steps | body: `environment`, `attested_nonce_hex`, `attested_key_id_hex?`, `receipt_environment`; the cert-chain step is DEFERRED (it runs where Apple's root cert lives - likely your device pass) |
| `POST /api/v1/attest/{key_hash}/assertion` | advance the per-key monotone counter | body: `environment`, `assertion_counter` (uint64). Replays and rollbacks are named 409s |
| `GET /api/v1/attest/{key_hash}/state` | read the persisted state | `attest_state` can only ever read `server_checks_passed` - the DB CHECK constraint forbids `apple_attested` |

Auth: `X-Device-Token` on every call (the W009 identity layer,
revocation-checked).

## The one formula the client must implement

```
nonce = SHA-256(challenge_bytes || key_hash_bytes)
```

`challenge_bytes` = the raw 32 bytes behind `challenge_b64` (hex
text today - treat `challenge_b64` as hex, 64 chars).
`key_hash_bytes` = the 32 bytes of the key hash. Apple's
`ASSecurity.generateAppleNonce`/attestation flow signs this nonce;
the server recomputes it in `complete` and a mismatch is a 400
`nonce_mismatch`.

## Honest vocabulary (pinned in three places)

The state can only ever be `server_checks_passed`. The response
`note` says, verbatim: this is NOT 'apple_attested'. The CHECK
constraint in the v16 schema enforces it at rest. Mac UI should
adopt the `AttestationDisplay` Swift model (WorkCamModels) which
mirrors exactly this vocabulary with two-sided copy.

## Fault dictionary (named refusals -> what Mac should do)

| HTTP | code | Meaning | Client action |
|---|---|---|---|
| 401 | unauthorized | no/invalid device token | re-enroll |
| 400 | bad_key_hash | not 64 lowercase hex | check the key id derivation |
| 409 | challenge_already_used | the challenge was consumed (retry after crash is the normal cause) | request a NEW challenge, never replay |
| 409 | challenge_expired | 5-min TTL + 15s skew headroom passed | new challenge |
| 400 | nonce_mismatch | recomputed SHA-256 differs | verify the nonce formula and byte order FIRST (this is almost always a concat/endianness bug) |
| 400 | key_id_mismatch | attested key id != the path key hash | the App Attest key must be THE enrolled key's hash |
| 409 | environment_mismatch | requested/receipt environment != the issued challenge's | sandbox stays sandbox; fix the app configuration |
| 409 | attestation_not_validated | assertion before a completed attestation | complete the attestation first |
| 409 | assertion_counter_replay | counter sent twice | read the assertion counter from the new response each time, never cache |
| 409 | assertion_counter_rollback | counter went backwards | never happens in the Apple flow - investigate the client |

## Quick triage curl equivalents (for Mac's tooling)

```
# 1. enroll a device (W009), then:
curl -X POST $BASE/api/v1/attest/$KEYHASH/challenge \
     -H "X-Device-Token: $TOKEN"
# -> note the challenge_b64

# 2. compute nonce = sha256(challenge || keyhash), then:
curl -X POST $BASE/api/v1/attest/$KEYHASH/complete \
     -H "X-Device-Token: $TOKEN" \
     -d "{\"environment\":\"production\",
          \"attested_nonce_hex\":\"$NONCE\",
          \"attested_key_id_hex\":\"$KEYHASH\",
          \"receipt_environment\":\"production\"}"

# 3. state read:
curl $BASE/api/v1/attest/$KEYHASH/state \
     -H "X-Device-Token: $TOKEN"
```

## What Windows does NOT claim here

- No Apple root certificate is in this repo. The cert-chain check
  runs where Apple's root lives (the device pass / production
  verifier). The `complete` response lists it under
  `checks_deferred`.
- SYNTHETIC test fixtures (locally-derived nonces in the suite)
  prove the server contract only - they are never a device
  attestation.
- The Mac flow remains NOT_ATTESTED until a REAL Apple attestation
  completes on a REAL device - recorded in the dashboard as
  DEVICE_PENDING.
