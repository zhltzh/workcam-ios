# RC6 Experimental Pool — Definition (TM-06 J04)

Status: DEFINITION · 2026-11-29 · RC6 is a POOL, not a release.
Parent baseline: TM-05 `528f0a5` → TM-06 line `dev/windows-tm06`.
Frozen lines untouched: RC4 `01a70c3`; RC5 pool (doc) unchanged.

## What RC6 holds

The advanced candidates authored during TM-06 that carry REAL
Windows-verified evidence but require a review (Mac + lead, or
product, or device acceptance) before stable promotion:

| Candidate | Evidence today | Promotion gate |
|---|---|---|
| **Evidence protocol v2 candidate** (`techlab/evidence_v2/`, schema `WorkCam-Sig-v2-CANDIDATE`) | 34 tests: per-field tamper coverage, C01 gaps closed by bytes (gps source/fix_time/missing_reason/time-trust/burst), float grammar == v1.1, domain separator distinct, newline-injection refused, presence/absence consistency | Mac + lead protocol review; then a joint sign-off record. Historical v1/v1.1 payloads are NEVER modified |
| App Attest server endpoints (C11, in progress) | 15 store/contract tests | Mac device-pass (real attestations); synthetic certs never counted |
| SE-key ↔ attest binding candidate (C12) | — | protocol review like v2 |
| Wall/floor flatness experiment (D10) | — | algorithm review + device data |
| Scene classification research (E12) | — | license-clean eval first (E14) |

## Rules (identical discipline to RC5)

1. Candidates promote INDIVIDUALLY, each citing its exact test
   evidence from the status matrix — never as a batch.
2. Promotion removes isolation ONLY in the same commit that adds
   stable-suite tests.
3. The freeze candidate then moves forward as a new SHA; frozen
   lines never rewrite.
4. Nothing in RC6 may be described as a product capability; the
   CANDIDATE labels are part of the payloads themselves (the v2
   domain separator literally spells "CANDIDATE").
