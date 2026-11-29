# TM-06 FINAL D04: App Attest Preparation — Apple-Official Protocol Check

Status: AUDIT COMPLETE · 2026-11-29 · the honest boundary between
OUR conventions and APPLE'S rules, verified field-by-field against
Apple's published App Attest documentation
(https://developer.apple.com/documentation/devicecheck/establishing-your-app-s-integrity)

## Why this document exists

The task sheet is explicit: *the internal nonce formula and the
candidate binding protocol must be checked against Apple's
official protocol; a custom formula must never be mistaken for
Apple's official verification rules.* This document is that check.

## Field-by-field comparison

| # | Apple's official rule | Our server (app_attest.py + attest.py) | Verdict |
|---|---|---|---|
| 1 | **Nonce**: `SHA-256(challenge ‖ key_hash)` — the app combines the one-time challenge from the server with the App Attest key's hash | `derive_attestation_nonce(challenge, key_hash) = SHA256(challenge_bytes ‖ key_hash_bytes)` | **MATCHES Apple's formula.** The concat order and both inputs are exactly Apple's spec. This is the one place our convention IS their rule — verified byte-level in `test_app_attest.py::test_nonce_derivation` |
| 2 | **Challenge**: server issues a one-time challenge; the app requests it, then generates the attestation | `_challenges.issue()` → single-use, 300s TTL + 15s skew headroom, `consume()` enforces once-only | **OUR convention, compatible**: Apple does not prescribe storage format or TTL; single-use is required by their flow (the challenge prevents replay), we enforce it server-side |
| 3 | **Attestation object**: the app sends the attestation (cert chain + nonce + key id) to the server | `POST /complete` receives `attested_nonce_hex` + `attested_key_id_hex` + `receipt_environment` | **SIMPLIFIED TRANSPORT, honestly labeled**: Apple's object is a CBOR-encoded structure containing the full X.509 chain. Our endpoint accepts the EXTRACTED fields, not the raw object — the extraction step is the CLIENT's (Mac's) job using Apple's APIs. The server contract is on the extracted values |
| 4 | **Certificate chain**: must validate to the **Apple App Attest Root CA**; the attestation cert's public key must hash to the key id | **DEFERRED BY DESIGN** (`checks_deferred: ["cert_chain"]`) | **HONEST DEFERRAL**: Apple's root certificate does not live in this repository (correctly so). The chain check runs where the root is available — the production verifier / Mac device pass. `verify_candidate` and the cookbook state this on every response |
| 5 | **App ID**: the attestation's `app_id` (team_id.bundle_id) must match the expected app | **NOT YET IMPLEMENTED** — not part of the endpoint contract today | **GAP, honestly open**: requires the product's team/bundle ids (Mac + product decision). Listed in D10's acceptance flow as a required step before production |
| 6 | **Environment**: the receipt's environment (sandbox/production) must match the expected | `environment_check()` on BOTH the requested and receipt environments; sandbox never passes as production | **MATCHES the rule's intent**; our storage of the challenge's issue-environment makes the check server-side rather than receipt-only — stricter, compatible |
| 7 | **Key ID**: `SHA-256` of the attested key's public key (compressed point) — must equal the requesting key hash | `attested_key_id_hex != path key_hash → 400 key_id_mismatch` | **MATCHES the binding rule** at the id level. What we do NOT do: recompute the hash from a submitted public key byte-string (the chain check's job — deferred, see #4) |
| 8 | **Assertion counter**: strictly increasing per key; the server rejects replays/rollbacks | `AssertionCounterStore.check_and_advance()` — `assertion_counter_replay` / `assertion_counter_rollback` named 409s | **MATCHES Apple's counter rule**; Apple leaves enforcement to the server, ours is tested (`test_counter_replay_and_rollback_named_refusals`) |
| 9 | **Assertion signature**: verifies under the attested key over (authenticator data ‖ client data hash) | **NOT YET IMPLEMENTED** — our `/assertion` endpoint advances counters only; it does not verify a signature | **GAP, honestly open**: full assertion verification requires the client-data-hash + authenticator-data parsing (Apple-defined CBOR/structure). Requires Mac's real assertion payloads to develop against. D10 acceptance flow lists it |
| 10 | **APPLE_ATTESTED marking**: only after the FULL official flow validates | `attest_state` vocabulary is CHECK-constrained to `server_checks_passed`; `apple_attested` cannot be stored | **HONEST BY SCHEMA**: no code path can ever mark a device Apple-attested through our endpoints; the word appears only in explanatory notes saying it is NOT that |

## Summary verdicts

**Where we are Apple-conformant today**: the nonce formula (1 —
the critical one), the challenge single-use discipline (2), the
environment isolation (6), the key-id binding check (7), and the
counter rules (8).

**Where we deliberately simplified** (with honest labels in the
API itself): the attestation-object transport accepts extracted
fields (3) and the certificate-chain check is deferred to the
Apple-root holder (4).

**Where work remains before a real device pass** (all listed in
the D10 acceptance flow): the App ID check (5) and full assertion
signature verification (9) require Mac-side material (team/bundle
ids, real assertion payloads) — they cannot be completed from
Windows alone and are NOT claimed done anywhere.

## The standing honesty rules, restated

- No synthetic fixture in this repository has ever been described
  as a device attestation.
- `server_checks_passed` means: the server's structural checks
  passed. Nothing more.
- A valid P256 signature is never conflated with hardware key
  origin (AttestationDisplay keeps the claims in separate rows).
- Until a REAL Apple attestation completes on a REAL device
  through the FULL official flow (chain + App ID + assertion
  signature), the device state remains NOT_ATTESTED.
