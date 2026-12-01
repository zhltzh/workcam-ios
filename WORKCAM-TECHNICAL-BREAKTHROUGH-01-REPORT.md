# WORKCAM TECHNICAL-BREAKTHROUGH-01 — Report

Status at: 2026-12-01 (the session through the A/B/C/E/D queues).
Baseline `b1c480c` → pushed through `36f0664` + the D10 batch
(local, network-stranded at press time with bundle backup).
Swift 398/0 (baseline 377 → +21), Python 2157+ (the full safety
net re-run in flight), schema v7, the defect ledger at #32.

## The five technical problems and their real states

### A — cross-resource transactions (12 items, all landed)

**Prior**: C16's one-transaction capture commit (MARATHON-02) —
real but UNPROVEN across a crash; recovery was directional
reasoning. **Real gap**: nothing spanned the file write and the
DB commit — a crash in between left an unreferenced file no
verdict could classify. **Added**: the v7 capture journal (the
intent log, three schema ladders in lockstep), the formal state
machine (PENDING spans both resources; the journal row dies IN
the commit transaction), the idempotent startup recovery, and
the frontier audit (orphans/dangling/digest-mismatch, reported,
NEVER deleted — the red line proven by counting files after the
audit). **Execution evidence**: CrashHarness.exe — a REAL
process killed via ExitProcess at four stages; the WAL rolls the
uncommitted transaction back ACROSS the death (stage 3), the
journal classifies every interrupted capture, and the audit
excludes journal-covered files from the orphan candidates.
CrashRecoveryTests 7/7 on real Windows. **In product**: yes
(ProductAssembly wires the recovery; CaptureSavePipeline writes
the journal; the commit deletes it in-transaction). **Gates**:
none — this leg is fully Windows-verified. **First-release
blocking**: no (the environmental gates are the only blockers).

### B — offline trusted time & location (10 items)

**Prior**: TM59's anchor-extrapolation + TM60's location quality
(inherited, re-verified). **Real gap**: nothing watched the WALL
clock (a user moving system time hours keeps the monotonic chain
unbroken and the model silent); no simulated-source vocabulary.
**Added**: the wall-clock guard (the offset-baseline detector:
consistent/backJump/forwardJump/chainBroken, the signed
deviation as evidence, the "detects CHANGE not intent" honesty
note in every verdict) + the isSimulatedBySoftware flag (three
honest states; absent is never evidence of genuineness) + the
cross-language vector suite (7 shared vectors, Swift 4/4 +
Python 2/2). **In product**: the guard ships in WorkCamTime; the
app's CLSourceInformation read already existed. **Gates**: the
on-device leg is P1-7 in the validation matrix. **Blocking**: no.

### C — evidence protocol & dual-key (10 items)

**Prior**: V1.1 canonical bytes + the real ECDSA vectors
(inherited). **Real gap found by the audit (defect #27)**: the
app-side payload copy had DRIFTED — 13 lines vs the protocol's
10 (four location lines vs one `location=none`) — a signature
over drifted bytes fails every real verifier. Fixed and pinned.
**Added**: the coverage audit test (the exact covered set + the
documented non-coverage), the tamper matrix (every covered
mutation moves bytes; truncation/reorder/smuggle/newline/reframe
all proven), and L7_app_attestation — the SEVENTH dimension with
the red lines in code: offline is the constant honest
"not_verifiable_offline"; a recorded attestation is REPORTED,
never re-derived; L7 NEVER upgrades L4. W018 45/45 (+3). **In
product**: the payload fix ships in CaptureSavePipeline; L7
ships in the public verifier. **Gates**: the server-side
attestation negative matrix is ACCOUNT_PENDING (never simulated,
never claimed). **Blocking**: no.

### D — multi-device sync (10 items)

D01-D08 were CLOSED at MARATHON-02 (re-verified, not re-counted).
**The real D10 gap**: no two-client end-to-end had ever run.
**Added**: the live-server harness — a real uvicorn + real
SQLite + TWO Swift clients over REAL HTTP: both enroll (two
distinct real P-256 points, enrollment proven KEY-SCOPED), both
drain (project → id bridge → photo with the REAL minted id),
the replayed submission returns the stored receipt as duplicate,
and the cross-owner probe (A submitting B's op id) executes
under A's identity with B's data untouched — asserted by reading
the SERVER'S OWN DATABASE, never the clients' claims. HTTP 200
was never treated as success: the four fixture drifts (#29-#32)
were all caught as typed rejections/zero-drains. **In product**:
the enrollment client (package) + the transport's live-endpoint
setter. **Gates**: the chunked byte leg over live HTTP joins
next session; the device legs are P2 in the matrix. **Blocking**:
no.

### E — offline PDF & ZIP64 (10 items)

E01-E05, E09, E10 inherit J19/J20's real runs (the commit
contract, the layout stress, the failure protection — the PDF
RENDER itself remains XCODE_PENDING per E01's audit: the
contract test is never presented as generation verification).
**The E06-E08 gap**: ZIP64 had never existed. **Added**: the
Zip64Writer — the local-header extra field (0x0001) with 32-bit
placeholders, the central 8-byte sizes + 64-bit offsets, and
the EOCD64 record + locator + classic-EOCD tail; below the
boundary it stays CLASSICAL. **Execution evidence**: a 65,537-
entry archive (one OVER the 16-bit boundary) written on real
Windows, opened by Python's zipfile — every entry present,
bytes identical, the reader's CRC clean. Defect #28 (the
placeholder EOCD's count fields written 32-bit — a 26-byte
record) was caught by the Swift-side tail assertions BEFORE the
independent reader ran, and masked only by Python's
locator-following tolerance. **In product**: source-complete,
pending the app's export wiring. **Gates**: the >4GB payload leg
is P3-12 (a 4GB fixture is not a Windows CI object; the honest
scope is stated in the source). **Blocking**: no.

## F/G/H — second-phase status

Not started this session (the first-phase mandate); the queue
carries their inheritance (MeasurementCore's math, the
CompareReference isolation, the v5 confirmed-text store) and
they remain next in line. No first-release scope was expanded.

## The I-line running audit

- I01: the 80→200 mapping is in TECHNICAL-BREAKTHROUGH-01-QUEUE.md
  (no double counting: D01-D08 cite MARATHON-02's closures).
- I03 running: Swift 398/0, the Python full in flight, W018 45/45,
  mirror 9/9 at v7, the J16/E08 independent-reader legs green.
- I02/I04/I05: the call-graph audit, the clean-clone + license
  check, and the freeze land with the F/G/H sessions' close.

## The defect ledger (#23-#32, this round)

#23 the harness source entering the test target; #24 the
unsafeBitCast label; #25 the Windows PATH key casing; #26 two
test-side expectation slips; #27 the app-side V1.1 payload
drift (the round's most important find); #28 the ZIP64
placeholder-EOCD layout; #29 the hex-slice index crash; #30 the
enrollment key-scoping; #31 the photo schema gaps; #32 the
replay assertion's engine semantics. Every one caught by a real
run of the code that now pins it.

## Fixed SHAs

- `2475b23` feat(breakthrough-A01..A12) — the journal + the
  real-kill harness + the audits
- `d47b4ac` feat(breakthrough-B01..B10) — the wall-clock guard
  + the simulated-source flag
- `94bf6f9` feat(breakthrough-C01/C09/C10) — the coverage audit
  (defect #27) + the tamper matrix + L7
- `36f0664` feat(breakthrough-E06/E07/E08) — TRUE ZIP64
- (local, bundle-backed, network incident logged) the D10 batch
  + this report set

Frozen tags unchanged. No main merges, no force pushes, no
purchases, no public deploys.
