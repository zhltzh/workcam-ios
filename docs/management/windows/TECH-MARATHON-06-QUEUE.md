# WorkCam TECH-MARATHON-06 — 150-item queue (unattended overnight sprint)

Version: 2026-11-29 / ACTIVE
Owner: Windows main session (single continuous unattended run)
Source of truth: this sheet + `TECH-MARATHON-06-STATUS.json`
Baseline: `dev/windows-tm05` HEAD `528f0a5` (Python 1756/0, Swift
270/0, gate 12/12, TM-05 45/100 DV, 7 production defects fixed)
RC4 freeze: `01a70c3` (untouchable). RC5 pool defined (doc).
RC6: NEW experimental pool for THIS marathon's advanced candidates
(J04) — never contaminates stable lines.

## Phase order (tonight)

1. **KEY-03 batch 2**: evidence-protocol candidate (A02/A03 — the
   gaps the C01 audit found: gps source/fix-time signature
   coverage), time anchors (B01-B03), App Attest server (C11),
   W018 expansion (A14)
2. TM-05 remainder P0 closeout (C04/C09 etc.)
3. A/B/C/F queues
4. I queue (defect hunting with real evidence)
5. D/E/G/H queues; J runs continuously.

## Queues (150 items)

- **A (15, P0) trusted-evidence protocol deepening** — v1.1 audit
  (A01 = inherited TM-05 C01), protocol candidate v2 design, signed
  CaptureContext coverage, cross-language canonical vectors,
  Unicode/float/-0/null/order/time-format consistency, unknown-
  version refusal, legacy read/verify/export compat, coverage
  matrix, annotation/measurement/derivative relations, Merkle +
  inclusion proofs, checkpoints/chain head-tail/missing detection,
  external checkpoint candidates + truncation limits, cross-device
  wrong-association detection, W018 new+old protocol + per-field
  tamper, delivery: protocol candidate + vectors + Swift SDK + Mac
  intake notes.
- **B (15, P0) offline time & location** — server-signed time
  anchors deepening, RTT/uncertainty intervals, monotonic↔system
  mapping, restart invalidation, clock rollback/big-jump detection,
  TZ/DST isolation, long-offline trust states, snapshot aging,
  source/authorization/quality classification, stale/missing/
  negative-accuracy/illegal-coord handling, simulated-location +
  external-accessory marking, burst isolation consistency,
  distance/jump/speed advisories, TimeLocationCore package
  delivery. Configurable, justified, testable thresholds; quality
  hints never pose as location proof; offline time never described
  as server-confirmed.
- **C (15, P0) device identity & security** — lifecycle audit, key
  rotation + historical pubkeys, revocation/suspend/re-register,
  App Attest challenge single-consume/expiry/concurrency, cert
  chain candidate, nonce/app-id/env/key binding, counter
  concurrency/rollback, prod/dev isolation, trust roots config,
  real-HTTP attest endpoints, SE-key↔attest binding candidate,
  honest missing/failed/revoked attestation states, independent
  test matrix, Mac App Attest integration kit. Synthetic certs
  test-only; APPLE_ATTESTED only with real Apple proof; P256
  validity ≠ hardware origin.
- **D (15, P1) professional measurement** — coordinate systems/
  units/matrices, distance + error propagation, horizontal/
  vertical/height, multi-segment + closed paths, angles/slopes,
  parallelism/plumb/direction, polygon area, coplanarity/self-
  intersection/degeneracy, robust plane fit, wall/floor flatness
  experiment, cloud downsampling/index, volume PoC, raw-points/
  reference-plane/algorithm-version records, three-source LiDAR
  calibration statistics, MeasurementCore delivery. Mac owns real
  ARKit/LiDAR; no fabricated sensor data; no cm claims before
  device calibration; advanced measurement stays experimental.
- **E (15, P1) smart engineering images** — EXIF 8 orientations,
  original↔thumb coordinates, blur, exposure/contrast, perceptual
  hash retrieval, registration deepening, registration failure
  judgment, manual-align/rotate/scale model, offline OCR
  candidates, nameplate field extraction, text index + offline
  search, scene classification research, redaction derivatives,
  license-clean eval set + failure library, ImageCore delivery.
  Free/offline/commercial tech; no unclear-license data/models;
  human confirmation required; originals never touched.
- **F (15, P0) offline storage & sync** — atomic transactions,
  interrupt recovery state machine, incremental evidence index,
  orphan identification + safe recovery, outbox persistence,
  dependency graph scheduling, field-level conflicts, four
  resolution decisions, post-resolution new-ids + intent audit,
  cursors/filters/atomic commit, resumable upload/expiry/chunk
  verification, ACK-loss idempotent recovery, cancel/timeout/
  Retry-After/classification, cross-version migration + backup +
  restore, StorageCore/SyncCore + real-HTTP + fault-injection
  report. No silent overwrites; no evidence deletion; rejected
  receipts never reported as success.
- **G (15, P1) engineering business** — 8 template families
  (general/inspection/installation-acceptance/facility/roof-mep/
  defect/progress), conditional fields/dynamic forms/required
  rules, location model, deadlines/severity/ownership, B/P/A photo
  history, timeline + daily log candidates, asset records, unified
  business delivery with e2e samples. Generic candidates; no
  regulatory-compliance claims; no first-release-scope expansion.
- **H (15, P1) reports & evidence delivery** — six report types,
  A4/Letter, complex pagination/long notes/many photos, branding/
  report-ids, PDF evidence references + verification info, ZIP V2
  manifest, ZIP64 streaming + memory budget, offline browser
  verifier + readable report, C2PA/RFC3161/long-term experiments,
  ReportCore/ZIPCore + 12+ real samples. Real generated files;
  device-origin/file-integrity/signature/time/location all
  distinct; no legal-effect promises.
- **I (15, P0) extreme reliability & security** — 100k metadata,
  10k photos, multi-client concurrency, SQLite lock contention,
  process kill mid-write, disk-full/permissions, network flap/
  throttling, server restart + ACK loss, upload expiry + dup
  chunks, parser/ZIP fuzz, signature tamper/replay/identity
  misbinding, cross-user + tenant isolation, tiered soak, memory
  budgets, defect regression library + perf baselines + auto gates.
  Isolated temp DBs; no real-data damage; no host exhaustion; real
  durations/samples recorded.
- **J (15, P0) integration & release prep** — TM-05/TM-04
  reconciliation, RC4 freeze + RC5 pool maintenance, RC6 pool,
  WorkCamCore modularization, API compatibility, one-command
  intake, Mac Ready + pinned SHAs, English strings/units,
  accessibility/outdoor contrast, entitlement candidates, tenant
  experiments, Docker/local-deploy/ops, SBOM/licenses/privacy/App
  Store checklist, final clean-clone acceptance. No real payments,
  no purchases, no public deploys; RC6 is a pool, not a release.

## Standing rules

Persist this sheet + matrix; inherit verified work (no re-coding,
no inflating counts); real code first, tests second, docs last;
every defect gets a regression test; commit per stable package,
push per stable batch; network failure = local commits + bundle +
continue; single session with internal parallelism but never two
writers on one file; one blocked task never stops the run; paid/
irreversible/major-product decisions pause THAT task only; test
failures are fixed or honestly marked - gates are never lowered;
task count is not the goal. When executable work is done: final
regression, audit, delivery. No infinite task invention.

No main merges, no force push, no deleting historical photos, no
secrets, no fabricated tests, no fabricated Apple attestation, no
first-release-scope expansion.
