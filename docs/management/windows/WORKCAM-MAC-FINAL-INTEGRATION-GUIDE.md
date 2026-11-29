# WORKCAM MAC FINAL INTEGRATION GUIDE

Windows final handoff · FINAL-OFFENSIVE-01 L10 · 2026-11-29
Branch: `dev/windows-final-rc1` (the WINDOWS-FINAL-RC1 line)
Everything below cites real artifacts in this branch.

## Start here (three files, in order)

1. **`docs/management/windows/MAC-INTEGRATION-DASHBOARD.md`** —
   per-module interface/Mac-side state/intake verdict/gaps.
2. **`docs/management/windows/CAPABILITY-REGISTRY.json`** — the
   37 deduplicated capabilities with FINAL-vocabulary states
   (what is done, what is experimental, what waits on you).
3. **`docs/management/windows/TM-RECONCILED-LEDGER.json`** — the
   400-row deduplicated task ledger (audit trail, 34 inheritance
   edges).

## One command (the intake)

```bash
bash handoff/mac-ready/mac-intake-onecommand.sh
```

Four PASS/FAIL lines: backend bootstrap → full pytest →
`swift test` (WorkCamCore) → live-HTTP contract. Report the four
lines back — that IS the intake result.

## What you are receiving (17 manifest components)

| Group | Components | State |
|---|---|---|
| Swift core | WorkCamCore (8 targets, 288 tests, 0.4.0-rc4-candidate.1) | DESKTOP_VERIFIED on Windows; XCODE_PENDING surfaces are canImport-gated reference views |
| Sync SDK | OutboxEngine, FieldDiff, ConflictResolution, SyncRecovery, SyncBookkeeping + the B15 SDK doc (10-line intake path + failure matrix) | DESKTOP_VERIFIED |
| Evidence | v1/v1.1 stable service + **V2 REVIEW PACKAGE** (`docs/tech-lab/final-b10-v2-review-package.md`) + gateway + Merkle + cross-language vectors | stable = VERIFIED; v2 = REVIEW_REQUIRED (five decision points listed for you + lead) |
| Time/Location | CaptureContext + freshness + intervals + clock integrity + TZ isolation + jump advisories (`TIMELOCATION-CORE-PACKAGE.md` has the module map + your acceptance template) | DESKTOP_VERIFIED |
| Attest server | 4 live endpoints + **D04 Apple-protocol check** (`final-d04-apple-protocol-check.md`: our formula vs Apple's rules, honestly) + cookbook + AttestationDisplay Swift model | server LIVE; device pass = yours |
| Measurement | geometry + golden vectors + calibration stats + CSV template (`MEASUREMENT-CORE-PACKAGE.md`) | DESKTOP_VERIFIED; no accuracy claims until your real data |
| Business | templates, rules, location hierarchy, B/P/A, 4 closed e2e loops, 12 real PDFs | LIVE_HTTP_VERIFIED loops |
| Reports/ZIP | six engines + ZIP V2/ZIP64 + W018 + browser verifier | DESKTOP_VERIFIED |

## The three reviews that gate promotion (nothing ships unreviewed)

1. **V2 protocol** → the B10 package. Read the five decision
   points; sign off or direct changes. Historical bytes are
   untouched either way.
2. **App Attest device pass** → the D10 flow: real challenge →
   attestation (chain verify where the Apple root lives) →
   assertions. Until then the state stays NOT_ATTESTED — the
   schema cannot even store `apple_attested`.
3. **Entitlement tiers** (I01/I02) → product decision on
   Free/Pro/Team boundaries and the grace length.

## Known blockers (honest, unchanged)

- Docker: authored-never-built (no Docker Desktop on the Windows
  host). Native deploy verified. Script-level deploy test ready
  the moment a runtime exists.
- The D04 open gaps: App ID check + full assertion-signature
  verification need YOUR material (team/bundle ids, real
  assertion payloads).
- OCR recognition accuracy: the contract + samples are ours; the
  accuracy numbers are yours (device pass).
- Wall/floor flatness + scene classification: not started —
  recorded as EXPERIMENTAL/NOT_STARTED, never inflated.

## Non-negotiable invariants carried into your integration

- Originals are immutable; every fault-injection suite proves it.
- Rejected receipts are never success; duplicates are.
- A single conflict never blocks independent ops.
- Device time is a claim; server anchors are separate; freshness
  is advisory.
- P256 validity ≠ hardware origin; attestation ≠ APPLE_ATTESTED
  until the full official flow.
- English UI; the glossary gate bans marketing words.
