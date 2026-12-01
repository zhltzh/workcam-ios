# WORKCAM TECHNICAL-BREAKTHROUGH-01 — Queue (80 items)

Baseline: `b1c480c` (Swift 377/0, Python 2157/3sk/0, schema v6,
22-defect ledger, MARATHON-02 at 21 DV / 48 SI / 8 IP / 123 NS).
Branch: dev/windows-product-marathon-02 (continues).

## Inheritance (the 80 map onto the 200; no double counting)

- A01-A12 -> MARATHON-02 C16/C17 (the one-transaction capture
  commit) + C19 + B15: THIS round formalizes what C16 started -
  the cross-resource STATE MACHINE, the persistent journal, the
  fault-injection proof. New capability, not a re-count.
- B01-B10 -> E06/E07 lineage (time anchor, monotonic clock) +
  the location trust states: deepens drift/back-jump/reboot.
- C01-C10 -> E01-E15 lineage (SHA-256, SE source, V1.1) + W018:
  V2 candidate, canonical vectors, dual-key model.
- D01-D10 -> F01-F15 lineage (outbox/engine/transport/up/down):
  D01-D08 largely CLOSED by MARATHON-02 (real store, id bridge,
  chunked bytes, CAS, conflict UI); THIS round adds the
  two-client end-to-end + the remaining fault legs.
- E01-E10 -> J01-J20 lineage (layout/commit/stress): the PDF
  render gap, ZIP64 REAL format (the classic writer is done and
  inherited - E06+ must be true ZIP64, not re-proving STORED).
- F01-F10 -> H01-H15 lineage (MeasurementCore is inherited math;
  this round is uncertainty/error models + calibration tooling).
- G01-G08 -> I09/CompareReference lineage (the registration PoC):
  feature-matching research stays EXPERIMENTAL-isolated.
- H01-H05 -> I01-I10 lineage (OCRContract + confirmed store v5).
- I01-I05 -> N-lineage: the final audit/regression/freeze.

## A — cross-resource transactions & crash recovery (12)

A01 audit the REAL photo/evidence/SQLite/outbox commit order
A02 the cross-resource transaction STATE MACHINE (formal)
A03 the PERSISTENT transaction journal (the intent log)
A04 idempotent startup recovery (journal -> verdicts)
A05 orphan-file detection + safe quarantine (NEVER auto-delete)
A06 dangling-reference detection (rows whose file is gone)
A07 digest consistency (stored vs recomputed SHA-256)
A08 duplicate-callback / duplicate-commit protection
A09 process-kill injection at EVERY commit stage (a real harness)
A10 disk-full / file-lock / write-failure injection
A11 old-file protection + migration + backup restore
A12 the combined filesystem+SQLite fault test (real both)

Red lines: a file rename is NOT a cross-resource transaction
proof; unrecognized historical evidence is NEVER auto-deleted.

## B — offline trusted time & location (10)

B01 audit the time-anchor + monotonic-clock model
B02 clock-drift error bounds
B03 system-time back-jump / step detection
B04 post-reboot time-trust state
B05 long-offline -> re-online衔接
B06 location-sample freshness + capture freeze
B07 precise / coarse / missing location states
B08 jump / speed / trajectory plausibility assists
B09 simulated-location source + anomaly-warning source
B10 the time+location fault matrix, cross-language

Red lines: no absolute-trust claims; no all-GPS-spoofing claims;
every judgment carries evidence + limitation text.

## C — evidence protocol & dual-key (10)

C01 audit V1.1's real signature coverage
C02 the V2 protocol candidate + compat gateway (V1.1 stays live)
C03 canonical encoding + cross-language test vectors
C04 Secure Enclave key lifecycle source
C05 post-loss/rotation/revocation historical verification
C06 the App Attest independent key model
C07 attestation/assertion server negative tests
C08 the photo-signing key association candidate
C09 truncation/reorder/replay/tamper suite
C10 W018 offline verification + the 7-dimension trust state

Red lines: V2 never replaces V1.1 without review; no
APPLE_ATTESTED without real Apple; an attestation for one key
never auto-proves another key's hardware origin.

## D — multi-device sync consistency (10)

D01 audit the persistent outbox's real bindings (CLOSED at
    MARATHON-02 A14/F10 - re-verified, not re-counted)
D02 dependency isolation (CLOSED F05 - re-verified)
D03 idempotent requests + duplicate receipts (CLOSED F06)
D04 chunked upload + resume (CLOSED F07/F08)
D05 paged download + atomic cursor (CLOSED F09)
D06 project archive/edit conflicts (CLOSED B01/F11)
D07 remediation photo-role CAS conflicts (the wire leg of G12)
D08 take-server/keep-local/manual-merge (CLOSED F13)
D09 long-offline / server-restart / weak-net faults
D10 TWO real Swift clients <-> the real backend end-to-end

Red lines: HTTP 200 != business success; no silent overwrite or
dropped local ops.

## E — offline PDF & ZIP64 (10)

E01 audit the commit-contract vs the actual PDF generation gap
E02 the fully-offline layout core (INHERITED 10/10 - the gap is
    the renderer data-binding, not the math)
E03 Apple-native PDF render source (UIGraphicsPDFRenderer)
E04 the six report types' real data binding
E05 cross-page flow + orientation + large-image memory budget
E06 ZIP64 REAL format (EOCD64) - the classic writer is done and
    inherited; ZIP64 must be proven AS ZIP64
E07 chunked CRC + streaming file write
E08 large-size / many-entry / independent-reader tests
E09 evidence-pack missing-file / tamper / path-safety tests
E10 real file generation + failure protection + stress

## F — LiDAR error & measurement algorithms (10)

F01 audit the three depth sources (Raycast/Scene/Smoothed)
F02 depth-confidence filtering
F03 coordinate transforms + attitude error propagation
F04 outlier rejection + robust plane fitting
F05 distance/height/angle uncertainty models
F06 area & flatness error analysis
F07 volume estimation candidate + applicability conditions
F08 multi-frame fusion + repeat-measurement stability
F09 real calibration CSV capture/analysis/reference logging
F10 measurement-quality hints + the device acceptance tool

Red lines: inherit MeasurementCore; no synthetic-data precision
claims; advanced stays experiment-isolated.

## G — remediation photo alignment (8)

G01 legal test-sample + license inventory
G02 lightweight feature matching (ORB-class) research
G03 RANSAC robust matching
G04 affine + homography transforms
G05 illumination normalization + local-change handling
G06 match-quality assessment + failure refusal
G07 manual adjust + compare derivative source
G08 real-sample evaluation + original-untouched test

Red lines: no unclear-license dependencies; no auto-accept; the
original + signature are never touched; stays isolated until
production quality.

## H — engineering OCR & image quality (5)

H01 nameplate perspective/reflective/low-light preprocessing
    candidates
H02 model/serial/parameter field parsing
H03 recognition -> human confirm -> persistence (v5 INHERITED;
    H03 deepens the confirm UX data path)
H04 blur/exposure/quality assist assessment
H05 real-sample evaluation + the failure-case library

## I — audit & delivery (5)

I01 the 200-vs-80 inheritance check
I02 the product call-graph / placeholder / safety-boundary audit
I03 Python + Windows Swift + real SQLite + HTTP + cross-language
    full regression
I04 clean clone + dependency licenses + security + delivery
    scripts
I05 freeze the candidate + the unified report

## Deliverables

- WORKCAM-TECHNICAL-BREAKTHROUGH-01-REPORT.md
- WORKCAM-TECHNICAL-RISK-REGISTER.json
- WORKCAM-MAC-DEVICE-VALIDATION-MATRIX.md

Every item must state: prior implementation + fixed SHA, the
real gap, what was added, the execution evidence, the technical
limits, in-product-or-not, Xcode/device/account dependency,
first-release-blocking-or-not.

Frozen tags unchanged; no main merges; no force pushes; no
deleting history; no purchases; no public deploys.
