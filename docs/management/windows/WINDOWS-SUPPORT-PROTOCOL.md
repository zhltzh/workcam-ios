# Windows Support Protocol — MAC-FINAL-INTEGRATION-01

Effective 2026-11-29 · the operational contract for the
Windows-side support role defined in the MAC-FINAL-INTEGRATION-01
task sheet.

## The division, restated

Mac now owns the product mainline (M01-M06). Windows owns:
cross-platform component defects, protocol/backend/database/
algorithm issues, and every fix that does not require Apple
tooling. **The Windows session does not execute Xcode builds,
device installs, AVFoundation/Core Location/Secure Enclave/App
Attest-client/ARKit work, or UI acceptance — and will never
fabricate results for any of them.**

## The freeze is immutable

- `WINDOWS-FINAL-RC1` (tag `b78ef73` → commit `88c7a2e`) is the
  delivery baseline Mac integrates against. It is never rewritten.
- All fixes land on **`dev/windows-final-rc1-patches`**
  (branched from the freeze commit). Every fix ships as:
  1. the minimal patch,
  2. a regression test that fails on the frozen code and passes
     on the patch,
  3. the full-suite re-run numbers,
  4. a new pinned SHA Mac can adopt per-component (cherry-pick
     or branch-merge at Mac's discretion — the tag still stands).

## Defect intake (Mac → Windows)

One JSON per defect, using
`handoff/mac-ready/windows-defect-report-template.json`. Every
field mandatory; the repro must be minimal and self-contained;
the error log is verbatim. File it in the repo (e.g.
`docs/management/mac/defects/`) or open the PR with the JSON.

**Triage rules:**
- `blocker-alpha` (per the task sheet's Alpha blocking
  conditions: original loss, signature misverification, offline
  capture unrecoverable, sync data loss/false success, core
  capture broken, reports unexportable, crashes, false trust
  claims) → Windows treats it as the next commit, ahead of
  everything else.
- `major` → same working session.
- `minor` → batched.

**What Windows will NOT do on a defect report:** weaken a gate,
delete a test, or "fix" a component by narrowing its documented
contract. If the report turns out to be expected behavior, the
response cites the contract line instead.

## Known honest gaps awaiting Mac material (from the blockers list)

So Mac does not re-file what is already tracked
(FINAL-A09-BLOCKERS.md):
1. App Attest cert-chain verification — runs where Apple's root
   lives (Mac/production verifier).
2. App ID check — needs team_id/bundle_id.
3. Full assertion-signature verification — needs real assertion
   payloads from a real device.
4. OCR recognition accuracy — device pass on the 108-sample set.
5. Real-device measurement accuracy — Mac calibration CSVs.
6. mac-intake one-command execution — the four PASS/FAIL lines
   exist only after one Mac run.

## What Windows verified at handoff (already done, citable)

- Remote tag/branch integrity: tag → `88c7a2e`, matches the
  local freeze exactly.
- The four handoff entry files + live-contract script all
  present at the tag; the intake script's step-4 invocation
  matches the live script's real interface.
- Mac KEY-03 branch real HEAD at handoff: `9c7cfd7`
  (Draft PR #31; device blocker CoreDevice 12051 recorded in
  the KEY-03 report — Mac's own honest finding, not ours to fix).
