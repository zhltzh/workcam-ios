# WorkCam WINDOWS-FINAL-RC2 — 100-item queue (parallel development & deepening)

Version: 2026-11-29 / ACTIVE
Owner: Windows session (parallel to Mac's product mainline)
Source of truth: this sheet + `FINAL-RC2-STATUS.json`
Baseline: tag `WINDOWS-FINAL-RC1` → commit `88c7a2e` (IMMUTABLE;
Python 1943/0, Swift 288/0, gate 14/14, FINAL-01 85 DV / 22 IP /
12 NS / 1 REVIEW_REQUIRED)
Branch: `dev/windows-final-rc2` (built on the support line
`dev/windows-final-rc1-patches` @ `280c18a`, so the defect-report
and alpha-matrix scaffolds ride along)
Mac line: `codex/workcam-mac-key-03` @ `9c7cfd7` at kickoff; J
items track it continuously.

## Priority rule (the task sheet's, enforced)

**Mac-reported integration defects outrank every non-core work
item.** Ordinary development proceeds autonomously otherwise.

## Queues

- **A (10) remainder closeout** — verify the 22 named continuation
  slices against real code/tests (A01) and finish the Windows-
  executable share (A02); audit the 12 NOT_STARTED (A03) and
  implement the Apple-independent share (A04); V2 pre-review tech
  analysis (A05); ledger-vs-registry reconciliation (A06);
  generic-interface gap pass (A07); placeholder/temp-logic audit
  (A08); Docker + cross-platform blocker work (A09); the final
  legacy list with real dependencies (A10).
- **B (10, P0) App Attest server-side** — implement the Apple-
  official verification logic so the ONLY remaining gap is real
  Apple material (synthetic test chains prove the LOGIC; states
  stay honest): cert-chain module w/ configurable trust root
  (B01/B02), attestation-object CBOR parsing + strict field
  validation (B03), App ID / Team ID / Bundle ID binding (B04),
  Apple nonce + client-data-hash verification (B05), assertion
  signature verification (B06), counter atomicity + replay
  (B07, extending the live lane), SE-key binding candidate (B08),
  hostile-input regression matrix (B09: bad chains, wrong
  identities, tampered signatures, concurrency), the complete
  server + HTTP + Swift-client contract + Mac tooling (B10).
  DEVICE_PENDING until real end-to-end; APPLE_ATTESTED never
  enabled without it.
- **C (10, P0) trusted evidence** — V2 five-decision technical
  comparison + risk analysis (C01), bidirectional cross-language
  sign/verify complete (C02), field coverage + canonical
  serialization (C03), mixed-protocol evidence packages (C04),
  post-rotation historical verification (C05), Merkle batch
  proofs + missing-record detection (C06), external checkpoint
  candidates (C07), C2PA/RFC3161 experiments (C08), browser
  verifier + readable report (C09), hostile-evidence-package /
  tamper / protocol-downgrade tests (C10). V2 stays a candidate.
- **D (10, P0) sync reliability** — multi-device same-project
  editing (D01), field conflicts + manual merge (D02),
  take-server/keep-local (D03), op dependencies + failure
  isolation (D04), long-offline batch sync (D05), upload
  interruption/expiry/restart (D06), atomic original↔record
  association (D07), DB corruption/backup/restore (D08),
  cross-version client/server compat (D09), multi-client real-
  HTTP stress + faults (D10). Originals never overwritten;
  failures never masked as success; user edits never silently
  dropped.
- **E (10) measurement** — multi-segment/complex coordinates
  (E01), height/plumb/slope (E02), complex polygons (E03),
  wall/floor plane fitting (E04), flatness experiment (E05),
  volume experiments (E06), cloud downsampling/index (E07),
  error propagation/uncertainty (E08), three-mode calibration
  tools (E09), advanced MeasurementCore candidate + reproducible
  math tests (E10). No fabricated LiDAR data; no uncalibrated
  accuracy claims; advanced measurement stays default-off.
- **F (10) smart images** — quality detection (F01), duplicates
  (F02), registration deepening (F03), failure detection +
  manual correction (F04), OCR eval on the 108-sample set (F05),
  nameplate field extraction (F06), text index + offline search
  (F07), scene classification candidate (F08), redaction +
  derivative protection (F09), eval report + Swift interface
  (F10). Offline/free/commercially-usable only; no big models or
  paid APIs without review.
- **G (10) reports** — six templates (G01), TOC + page numbers
  (G02), project/area/floor/device grouping (G03), B/P/A
  auto-layout (G04), measurement + error + calibration display
  (G05), branding (G06), long notes/tables/cross-page (G07),
  100/500/1000-photo stress (G08), ZIP64 streaming + independent
  verification (G09), real PDF samples + engine + Mac component
  (G10). Real files, real content verification.
- **H (10) business & commerce** — 8 template families (H01),
  dynamic checklists (H02), deadlines/owners/severity (H03),
  construction logs + timeline (H04), assets + maintenance
  (H05), batch classify/name/tag (H06), entitlement candidates
  (H07), team/role candidates (H08), tenant isolation + audit
  candidates (H09), enterprise export/backup/portability (H10).
  All candidates quarantined; no pricing decisions; no real
  payments.
- **I (10) performance/security/ops** — 100k-record perf (I01),
  10k-photo index/search (I02), large-image/report/ZIP memory
  budgets (I03), lock contention/high concurrency (I04), 30min+
  soak (I05), API security/auth/isolation (I06), dependency
  vulns/licenses/SBOM (I07), local deploy/Docker/env checks
  (I08), health checks/logging/monitoring/diagnostics (I09),
  backup/restore/upgrade/rollback (I10). No servers purchased;
  no public deploys; isolated test environments only.
- **J (10, continuous) Mac support & delivery** — track the Mac
  line (J01), interface diff analysis (J02), Swift-package
  compatibility (J03), intake script (J04), dependency/compat
  matrix (J05), minimal repro tests for Mac issues (J06), Mac
  defects fixed first (J07), per-component patch SHAs (J08), full
  gate runs (J09), the RC2 candidate + report (J10). Stable
  fixes ship immediately, never batched behind the 100.

## Standing rules

Real evidence or no state change; no gate lowering; RC1/tag
immutable; no main merges; no force push; no original deletion;
no secrets; no purchases/public deploys/payments; synthetic
material never described as device proof; honest DEVICE_PENDING
until real Apple material closes the loop; V2 stays a candidate;
advanced/enterprise candidates quarantined; Mac-reported defects
first; when executable work is done, stop expanding and freeze.
