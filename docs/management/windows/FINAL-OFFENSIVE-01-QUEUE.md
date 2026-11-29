# WorkCam FINAL-OFFENSIVE-01 — 120-item queue (final concentrated day)

Version: 2026-11-29 / ACTIVE (the LAST large-scale marathon)
Owner: Windows main session
Source of truth: this sheet + `FINAL-OFFENSIVE-01-STATUS.json`
Baseline: `dev/windows-tm06` HEAD `48c9d82` (Python 1923/0,
Swift 288/0, gate 12/12, OpenAPI 79/92, migrations v1..v16,
ledger 400 rows/0 dupes/34 edges, manifest 17 components @29fad22)
Frozen: RC4 `01a70c3`, RC5 pool doc, RC6 pool doc (untouchable).
Deliverable at close: **WINDOWS-FINAL-RC1** = the frozen SHA of
this branch with its full test evidence. NOT an App Store release.

## Final-state vocabulary (per the task sheet)

DESKTOP_VERIFIED / LIVE_HTTP_VERIFIED / MAC_INTEGRATION_PENDING /
DEVICE_PENDING / EXPERIMENTAL / REVIEW_REQUIRED / BLOCKED /
NOT_STARTED. Historical DV items keep their DV state in their
own matrices; FINAL items cite the evidence they close against.

## Queues

- **A (10, P0) historical closeout** — full re-audit incl.
  TM01-100/MARATHON-03..06/IS/W-X, the unique capability
  registry (A02), TM-04/05/06 remainder execution (A03-A07),
  evidence-vs-source re-verification (A08), blockers list (A09),
  the one final matrix (A10).
- **B (10, P0) trusted evidence final** — v2 candidate complete
  (B01), the real cross-language sign/verify matrix incl. the
  reverse direction (B02), capture-context coverage verification
  (B03), historical + unknown-version safety (B04), edge-case
  serialization (B05), Merkle + missing records + batch (B06),
  checkpoints + external anchoring candidates + truncation limits
  (B07), verifiable relations across originals/annotations/
  measurements/derivatives/reports (B08), W018 expansion +
  per-field tamper (B09), the complete V2 REVIEW PACKAGE (B10).
- **C (10, P0) time & location final** — anchors + RTT (C01),
  uncertainty + offline aging (C02), monotonic/system/restart
  (C03), rollback/jump/TZ/DST (C04), snapshot pinning (C05),
  missing/denied/stale/illegal handling (C06), the independent
  quality model (C07), burst isolation + jump/speed (C08),
  TimeLocationCore packaging + import (C09), KEY-03+ intake
  contract + device acceptance template (C10).
- **D (10, P0) device identity final** — lifecycle (D01),
  rotation/revocation/history (D02), challenge/nonce/expiry/
  concurrency/replay (D03), **Apple-official protocol check of our
  prep** (D04 - the internal nonce formula must be honestly
  labeled against Apple's spec), counter atomicity (D05),
  SE-key binding candidate (D06), the seven-claim display (D07),
  real-HTTP + OpenAPI + client + triage (D08), hostile-certificate
  / wrong-env / duplicate-challenge / misbinding tests (D09),
  final attest integration package (D10).
- **E (10)** measurement final — coords/matrices/units (E01),
  distances (E02), angles/slopes (E03), polygons (E04), plane fit
  (E05), cloud downsampling/index (E06), flatness/volume
  candidates (E07), per-mode calibration (E08), statistics report
  (E09), MeasurementCore delivery (E10).
- **F (10)** smart images final — EXIF + preview transforms (F01),
  watermark rules (F02), annotations + hit-testing + undo (F03),
  quality advisories (F04), duplicates (F05), registration +
  failure judgment + manual align (F06), OCR + nameplates + text
  index (F07), scene classification candidate + human confirm
  (F08), redaction (F09), ImageCore delivery (F10).
- **G (10, P0) storage & sync final** — atomic transactions (G01),
  crash recovery + orphans (G02), SQLite index/cache/scan (G03),
  outbox + dependency graph (G04), four conflict decisions (G05),
  safe associations + version control (G06), cursors/tombstones/
  atomic commit (G07), chunked upload + resume + expiry + ACK
  loss (G08), cancel/timeout/Retry-After/envelopes (G09),
  StorageCore/SyncCore delivery + migration + fault report (G10).
- **H (10)** business final — 8 templates (H01), dynamic forms
  (H02), location model (H03), issue lifecycle (H04), B/P/A (H05),
  batch + naming + search (H06), daily log + timeline (H07),
  assets (H08), the closed business loops (H09), Models/
  ViewModels/rules delivery (H10).
- **I (10)** reports final — six engines (I01), A4/Letter (I02),
  complex pagination (I03), branding/config (I04), evidence refs
  in PDF (I05), ZIP V2 (I06), ZIP64 (I07), browser verifier (I08),
  C2PA/RFC3161/long-term closeout (I09), ReportCore/ZIPCore
  delivery (I10).
- **J (10)** product components final — WorkCamCore modules +
  versioning (J01), error models (J02), English/units (J03),
  Field Pro tokens (J04), ViewModels (J05), accessibility (J06),
  entitlements (J07), tenant experiments (J08), portability/
  privacy/budgets (J09), the full generic-Swift delivery + UI
  reference (J10).
- **K (10, P0) final extreme testing** — full Python/Swift (K01),
  contracts/HTTP/cross-language/version-compat (K02), all
  migration paths (K03), 100k/10k scale (K04), report stress
  (K05), concurrency/locks/idempotency (K06), crash/disk/
  corruption (K07), weak network/restart/ACK (K08), tamper/ZIP/
  fuzz/deps/sensitive (K09), soak + baselines + gates (K10).
- **L (10, P0) final delivery** — component re-audit (L01),
  dependency/compat matrix (L02), one-command intake + env check
  (L03), dashboard refresh (L04), pinned-SHA package set (L05),
  clean clone + offline build (L06), Docker-or-alternative +
  honest blockers (L07), SBOM/licenses/privacy/release checklist
  (L08), **WINDOWS-FINAL-RC1 freeze** (L09), the unified final
  report + bundles + Mac handbook (L10).

## Execution order (per the sheet)

1. Historical reconciliation + immediate delivery (A, then hand
   the V2 package/CaptureContext/time-location/attest server to
   Mac without waiting)
2. B/C/D/G core closeout
3. E/F/H/I/J business + algorithms
4. K/L final quality + delivery
FINAL-A continuous.

## Standing rules

Real evidence or no state change; no gate lowering; no main
merges; no force push; no original-photo deletion; no secrets;
no purchases; no real payments; no public deploys; synthetic
material never described as device proof; internal nonce formula
honestly labeled against Apple's official spec; unreviewed
candidates (V2/C2PA/RFC3161/advanced measurement/smart images/
enterprise) never mixed into stable defaults. When executable
work is done: stop expanding, run the final regression, freeze.
