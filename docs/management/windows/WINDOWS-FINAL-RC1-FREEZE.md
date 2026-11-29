# WINDOWS-FINAL-RC1 — Freeze Declaration

**Frozen**: 2026-11-29 · **Branch**: `dev/windows-final-rc1` ·
**Tag**: `WINDOWS-FINAL-RC1`

WINDOWS-FINAL-RC1 is the Windows component delivery candidate.
It is NOT an iOS App Store release.

## Freeze evidence (executed at this line, this day)

| Check | Result |
|---|---|
| Python full suite | **1943 passed / 3 skipped / 0 failed** (exit 0) |
| Swift full suite (real Windows 6.4.3 toolchain) | **288 tests / 0 failures** (exit 0) |
| Quality gate | **CANDIDATE GATE: PASSED — all 14 checks** (evidence schema, OpenAPI 92 ops live==repo, migrations v1..v16 fresh-install + rollback, dependency lock, vectors, doc links, 3-way sensitive scan, prod/experimental isolation, ZIP safety, licenses, handoff manifest) |
| Clean-clone integrity | **44/44 deliverables present** in a fresh single-branch clone |
| OSV dependency scan (real, via proxy) | **0 known vulnerabilities** across 39 components |
| Reconciled ledger | 400 rows, 0 duplicate ids, 34 inheritance edges, 3/3 matrices match |
| Capability registry | 37 deduplicated capabilities, FINAL-vocabulary states |
| RC4 freeze `01a70c3` | ancestor, untouched |

## What is inside (stable — Mac adopts)

WorkCamCore Swift Package 0.4.0-rc4-candidate.1 (8 targets, zero
external dependencies, 288 tests) · the sync SDK (outbox/
conflicts/recovery/cursors) · the evidence v1/v1.1 trusted
service + gateway + Merkle substrate · CaptureContext +
time/location components (intervals, clock integrity, TZ
isolation, jump advisories) · the attest server (4 live
endpoints, honest vocabulary, v16) + the Apple-protocol check ·
measurement core + calibration statistics · business rules +
location hierarchy + 4 closed e2e loops · six report engines +
12 real PDFs + ZIP V2/ZIP64 + W018 lane · entitlements/grace/
portability models · the full Mac handoff set (dashboard,
registry, ledger, blockers, packages, cookbook, integration
guide, one-command intake).

## What stays OUT (the boundary, unchanged)

- v2 protocol candidate, Merkle adoption, C2PA/TSA/LTV,
  registration PoC, volume/flatness, enterprise reserve, scene
  classification: **EXPERIMENTAL/REVIEW_REQUIRED — never in the
  stable defaults without the named review**
- Apple cert-chain verification, App ID check, assertion
  signature verification, OCR accuracy, real-device measurement
  accuracy, mac-intake execution: **MAC_INTEGRATION_PENDING /
  DEVICE_PENDING** (see FINAL-A09-BLOCKERS.md)
- Docker build: **BLOCKED** (no runtime on this host)

## Promotion rule (standing, unchanged)

Nothing in this freeze merges to main without the PR review.
Candidates promote individually, each citing its evidence, with
isolation removed only in the same commit that adds stable
tests.
