# WorkCam TECH-MARATHON-05 — 100-item queue (overnight maturity sprint)

Version: 2026-11-28 / ACTIVE
Owner: Windows main session (single continuous run, TM-05)
Source of truth: this sheet + `TECH-MARATHON-05-STATUS.json`
Baseline: `dev/windows-tm04` HEAD `4fbb766` (Python 1710 passed,
Swift 254/0, gate 12/12, TM-04 final 103/120 DV)
RC4 freeze: `01a70c3` (untouchable; all TM-05 work lands on the new
`dev/windows-tm05` line)
Mac: running KEY-03 — Windows ships the stable protocols it needs
(CaptureContext, location data model, App Attest server, time
anchors, W018) in batches, without waiting for the full 100.

## Priorities (tonight)

1. A queue — close out the TM-04 remainders (17 items, P0)
2. C queue — trusted-evidence deepening (CaptureContext, location
   signing protocol, time anchors, App Attest server prep)
3. F queue — extreme-scenario reliability (10 items, P0)
4. B/D/E queues — RC5 architecture, measurement SDK, smart photos
5. G/H/I queues — business, perf, commercial maturity
J runs continuously (RC4 freeze maintenance + RC5 candidate).

## A — TM-04 remainder closeout (17, P0)
A01 B10 final verification: cursors, pagination, atomic commit, filter isolation, fault recovery
A02 B14 upload-session expiry, server restart, cancel, resume
A03 C01 WorkCamCore module architecture + dependency audit
A04 C02 unified data models + historical compatibility
A05 C06 evidence-directory index, incremental scan, pagination
A06 C10 evidence protocol parsing, canonical serialization, version compat
A07 C11 time anchors + uncertainty algorithm verification
A08 C12 location-quality engine + anomaly scenarios
A09 D15 engineering-business Swift packaging
A10 F07 ZIP safety + hostile-input tests
A11 F10 C2PA / RFC3161 / long-term signature candidate experiments
A12 G09 security audit, parser fuzzing, sensitive scan
A13 I04 storage quota, cache budget, original-protection rules
A14 I08 accessibility spec + automated test references
A15 J04/J05/J07 freeze-point protocol, migrations, originals, clean-env re-verification
A16 Docker BLOCKED: survey free tooling; keep blocked if unsafe; complete reproducible deploy-test scripts (no purchases, no host security changes)
A17 reconcile CROSS_PLATFORM_PENDING + final 120-item audit

## B — RC5 core architecture (8)
B01 standalone RC5 development candidate (RC4 frozen)
B02 WorkCamCore dependency audit, no cycles
B03 public-API compatibility check + versioning strategy
B04 unified domain/network/persistence/user-visible error model
B05 physical isolation + feature flags for stable vs experimental
B06 DI: testable clock, filesystem, network, randomness
B07 layered execution: module / integration / real-HTTP tests
B08 automatic tracking of component versions, SHAs, envs, deps

## C — trusted-evidence deepening (10, core)
C01 audit which fields the evidence signature actually covers
C02 versioned CaptureContext (photo id, sample time, coordinates, accuracy, source, missing-reason)
C03 capture-time location snapshot pinning, expiry checks, burst isolation, cross-language vectors
C04 new evidence-protocol candidate compatible with signed v1.1 history (no modification of historical evidence)
C05 verifiable relations: originals, signatures, project links, annotations, measurements, derivatives
C06 server time anchors: monotonic clock, restart invalidation, clock rollback, uncertainty intervals
C07 App Attest server-side verification prep (cert chain, challenge, nonce, assertion, counter, env isolation, replay)
C08 device key registration, rotation, revocation, historical-signature validation, device-state lifecycle
C09 evidence chain / Merkle tree / signing checkpoints / external anchoring candidates; document local-chain truncation detection limits
C10 W018 verifier expansion: old+new protocols, tampered locations, wrong associations, missing signatures, untrusted device states

Hard distinctions enforced everywhere: file integrity vs signature
validity vs hardware key origin vs Apple device attestation vs time
source vs location quality vs server verification. Synthetic cert
material is never described as real device attestation. New
signature protocols promote only after Mac + lead review.

## D — measurement algorithms (10)
D01 3D vectors/matrices/coordinate systems/unit conversion
D02 horizontal/vertical/diagonal/multi-segment distances
D03 angles, slopes, plumb, parallelism
D04 irregular polygon area, coplanarity, self-intersection, degeneracy
D05 robust plane fitting + outlier rejection
D06 point-cloud filtering, voxel downsampling, spatial index
D07 wall/floor flatness research (isolated experiment)
D08 simple-volume PoC, applicable-geometry conditions
D09 calibration statistics engine (Raycast / Scene Depth / Smoothed separately)
D10 Swift measurement SDK + fixed vectors + error-analysis tools + Mac CSV import

Real reproducible math test data only; no LiDAR capture on Windows;
no cm-level accuracy claims before Mac calibration data.

## E — smart engineering photos (10, candidates)
E01 blur/exposure/contrast quality assessment deepening
E02 duplicate / near-duplicate candidates
E03 auto-registration PoC deepening
E04 registration-failure detection, confidence, manual-align fallback
E05 equipment nameplate OCR candidates (model/serial/fields)
E06 photo text index + offline search data model
E07 photo auto-classification candidates (equipment/walls/floors/pipes/areas)
E08 human confirmation + correction model for quality/OCR/classification
E09 face/plate/sensitive-area redaction derivatives
E10 unified image-algorithm evaluation set (accuracy, failures, timing, memory, licenses)

Free/offline/commercially-usable tech only; no unclear-license
models; no paid APIs; all smart results are ADVISORY.

## F — extreme-scenario reliability (10, P0)
F01 process kill during photo write
F02 original saved but signature not yet completed
F03 signature completed but project link not committed
F04 upload succeeded but client missed the ACK
F05 server committed but connection dropped
F06 Wi-Fi/cellular/offline flapping
F07 device clock rollback, timezone changes, restart, offline sync
F08 DB corruption, disk full, permission faults
F09 upgrade failure, interrupted migration, backup restore
F10 automatic fault-injection framework; every found defect gets a regression test

Acceptance: originals never overwritten/deleted; unconfirmed ops
never marked success; replays create no duplicate records; one
conflict never blocks independent tasks; failed recovery surfaces
explicitly.

## G — engineering business (10)
G01-G10: templates, checklists, remediation deadlines, B/P/A
relations, activity timeline, daily logs, asset records, entity
association queries, six report types at scale, full business
dataset + real-HTTP e2e. All candidates stay modular.

## H — large-scale performance (10)
H01-H10: 100k metadata queries, 10k photos index/scan, thumbnail
cache concurrency, chunked upload + streaming SHA-256, 100/500/
1000-photo PDFs, ZIP64 export, multi-client throughput, DB
long-run/WAL/backup, tiered soak, automated P50/P95/P99 reports.
Tiered stress only; never fill the user's disk; DESKTOP labels.

## I — commercial maturity (10)
I01-I10: tiers, offline license/restore, multi-tenant isolation,
org permission matrix, enterprise audit/portability, privacy
inventory, English UI/international units, accessibility + outdoor
contrast + one-hand rules, local deploy/ops diagnostics, SBOM +
release checklist. No pricing, no real payments, no purchases, no
public deploys, no automatic evidence deletion.

## J — RC5 integration & Mac ready (5, continuous)
J01 maintain RC4 freeze + RC5 pool
J02 per-candidate promotion gate with real evidence
J03 Mac Ready continuous updates
J04 clean clone + real Python/Swift tests + API contract + gates + e2e
J05 RC5 candidate, pinned SHAs, full matrix, unified report

## Standing rules
Persist this sheet + matrix; inherit verified work (no re-coding);
code first, tests second, docs last; every defect gets a regression
test; commit+push per stable module; network failure = local
commits + bundle + continue; single session, internal parallelism
allowed; no per-batch confirmation. Paid/irreversible/production/
delete/major-product decisions pause that task only. RC4 frozen.
No main merges, no force push, no original deletion, no secrets,
no fabricated tests, experiments never marketed as stable.
