# FINAL L02 — Component Dependency & Compatibility Matrix

2026-11-29 · the complete Windows delivery surface with its
dependency footprint and compatibility contracts.

## WorkCamCore Swift Package (the primary delivery)

- **Version**: `0.4.0-rc4-candidate.1` (VERSION file = the single
  source; `tools/j02_version_lock.py` gates it)
- **External dependencies**: **ZERO** (build-proven; any future
  `.package(...)` declaration FAILS the J02 gate — adding one is
  a DECISION_REQUIRED review)
- **Targets (8)**: WorkCamGeometry ← WorkCamEvidence ← WorkCamSync;
  WorkCamModels (→ WorkCamSync seam imports); WorkCamTime;
  WorkCamLocation; WorkCamEnterprise (EXPERIMENTAL quarantine,
  depends on Models+Sync)
- **Toolchain**: builds on Windows Swift 6.4.3 (ASCII scratch path
  required — lld-link CJK-path limitation) and on Apple toolchains
  (the 5 SwiftUI reference files are `#if canImport(SwiftUI)`
  gated; `tools/xcode_pending_checks.py` re-verifies the gates)
- **Compatibility contract**: zero external deps means zero
  dependency conflicts for Mac; the pinned VERSION binds manifest
  components to exactly what was Windows-verified

## Per-component dependency matrix

| ID | Component | Depends on | License class | Compatibility notes |
|---|---|---|---|---|
| 01 | EXIF golden vectors | none | CC data | dual-language; byte-stable |
| 02 | Business templates | none | — | pure data + rules |
| 03 | Swift business core | Foundation only | MIT-family (ours) | CryptoKit injected by the app side, never imported by core |
| 04 | Streaming ZIP | stdlib zipfile | PSF | ZIP64 forced; no third-party |
| 05 | Report models | reportlab | BSD-3 | pinned in requirements.txt; SBOM-scanned |
| 06 | evpack V2 | stdlib | — | — |
| 07 | Web verifier | none | — | browser Web Crypto; zero network |
| 08 | API contract | the live service | — | quality gate keeps live==repo (79 paths / 92 ops) |
| 09 | Sync protocol | W008 ledger lineage | — | receipt vocabulary fixed |
| 10 | Time/location core | none | — | pure Foundation math |
| 11 | Geometry algorithms | none | — | no numpy in the Swift path |
| 12 | Device acceptance kit | the components | — | the Mac checklist |
| 13 | OCR sample set | none | — | synthetic, zero scraped content |
| 14 | Registration PoC | none (isolated) | — | EXPERIMENTAL; stays in techlab |
| 15 | Attest server | W009 identity layer (live) | — | v16 schema; OpenAPI-gated |
| 16 | Calibration stats | none | — | pure math over imported CSV |
| 17 | Mac dashboard | none | — | regenerable from git trees |

## Server-side dependency posture

- Python backend: 39 installed (9 direct + 30 transitive),
  requirements.txt pinned, wheelhouse-backed offline install
- OSV.dev real scan (via proxy, 2026-11-29): **0 known
  vulnerabilities**; permissive-id counter note: pip-26.3 changed
  metadata shape — 39/39 still carry license metadata
- Database: SQLite WAL; migrations v1..v16 (fresh-install and
  stepwise-upgrade both matrix-tested)
- Docker: authored (W027), never built — see the blockers list

## Version pinning rules (unchanged, standing)

1. VERSION is the single source; the manifest binds components to
   it.
2. Zero external Swift deps is a GATE, not a convention.
3. Backend deps change only with a fresh OSV scan + a suite run.
4. RC4 (`01a70c3`) is frozen; this line (WINDOWS-FINAL-RC1) is the
   new delivery candidate; nothing merges to main without the PR
   review.
