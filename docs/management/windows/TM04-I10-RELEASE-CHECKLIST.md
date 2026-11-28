# TM-04 I10: Release Technical Checklist (candidate)

Status: CANDIDATE checklist assembled from VERIFIED facts · 2026-11-28
Scope: the technical preconditions for the first App Store / backend
submission. No pricing decisions, no store-metadata copy, no
marketing claims — the honesty rules apply to the checklist itself.

## 1. Dependency & license posture (VERIFIED this marathon)

- [x] Backend SBOM: CycloneDX 1.5, 39 installed (9 direct + 30
      transitive) — `docs/management/windows/TM04-SBOM.json`
- [x] OSV.dev vulnerability scan REALLY performed (via local
      proxy): pip 12 known CVEs found → remediated 25.0.1→26.3 →
      rescan **0 known vulnerabilities**
- [x] License gate: 9 known-permissive families (gate 12/12)
- [x] Swift side: WorkCamCore is ZERO-external-dependency, and the
      J02 gate fails any future `.package(...)` addition
- [x] Dependency lock installable offline from the wheelhouse
- [ ] Mac side: repeat the same SBOM+scan for the Xcode project's
      dependency graph (Mac task; WorkCamCore adds none by design)

## 2. Code & test evidence (VERIFIED at freeze `01a70c3`)

- [x] Backend: 1705 passed / 3 skipped / 0 failed
- [x] Swift (Windows real toolchain): 240 tests / 0 failures
- [x] Quality gate: 12/12 (migrations v1..v15, OpenAPI 88 ops
      live==repo, ZIP safety, prod/experimental isolation, sensitive
      scan 11 approved digests, test vectors, doc links)
- [x] RC3 untouched: `1f645b6` verified ancestor of the freeze
- [x] Perf: soak ladder 30s/5min/30min zero-error, monotone growth;
      G10 regression gate PASSED
- [ ] Mac: XCODE_PENDING views compile + full `swift test` on
      Apple toolchain (intake script reports this)
- [ ] Mac: TM55 device-acceptance checklist (ten items, unchanged)

## 3. Security posture (VERIFIED where Windows can verify)

- [x] Sensitive scan: no private-key material tracked; 11 approved
      test-vector digests
- [x] Auth: device enrollment = P-256 + enrollment code; token
      scoped per owner; cross-owner reads 404 (B13 pinned)
- [x] ZIP safety: bombs, traversal, case collisions rejected (gate)
- [x] Red-team suite: 10/10 (inherited TM-03, re-run in full pytest)
- [x] Fault injections: db-lock, disk-full path, process-kill,
      tmpfile-uncreatable, corrupted derivative (G08) — all typed
      failures, originals never touched
- [x] The 4 production defects found this marathon are fixed WITH
      regression tests (not just patched)
- [ ] App Attest / device integrity: Mac device flow (unchanged)

## 4. Privacy & compliance (candidate inventory in I06)

- [x] Data inventory: 9 categories with lifecycle + control
- [x] No analytics/ads SDKs (SBOM proves it)
- [x] No third-party network exposure (self-hosted backend)
- [x] OCR text searchable only after human confirmation (typed gate)
- [x] UI copy honesty: glossary gate bans marketing words
- [ ] Privacy policy / App Store privacy labels: product review
      (the I06 inventory is the source material)

## 5. Data integrity & user safety (VERIFIED)

- [x] Originals immutable (fsck discipline, fault-injection proven)
- [x] Deletion never auto-runs (I05 two-phase, engine deletes
      nothing; DECISION_REQUIRED stays)
- [x] Export = full portability with hash-verified manifest
- [x] Grace expiry never deletes data (features go dark, data stays)

## 6. Open items that BLOCK a submission (honest list)

1. Mac intake four lines (A07 — the only CROSS_PLATFORM_PENDING).
2. Docker deploy (I09): authored, never built — no Docker Desktop on
   this machine. Native deploy verified; pick one for v1.
3. Account-deletion server flow (I05 candidate): needs the product
   decision before any store submission.
4. Pricing/tiers (I01 matrix is logic-only): product decision.

## 7. Not blockers, recorded anyway

- Windows Swift builds need an ASCII scratch path (toolchain bug,
  documented in the manifest known-risks).
- soak p50 varies with host load ±tens of percent; the G10 gate
  compares relatively for exactly this reason.
