# WORKCAM TECHNICAL-BREAKTHROUGH-02 — Report (FINAL)

Branch `dev/windows-technical-breakthrough-02` (from the fixed
baseline `1cf2c63`), pushed through `c28b5d2` + the J-line
freeze. The 120-item round's mandate is discharged to the
state below; the J-line's final evidence: Swift 473/0, Python
2172/3sk/0, W018 45/45, schema v7, the clean-clone build
REPRODUCIBLE (the bundle clone: a from-zero build in 62.5s and
the full suite green), SBOM 39/0-vulns, the quality gate
PASSED, the defect ledger at #50.

## The queue's final tally (of the 120)

- A 10/10 — the independent audit (the A09 gap found and
  closed by I08 the same session)
- B 19/20 — the uncertainty layer + the calibration framework
  (B01-B09, B10-B20; B19's on-device CSV capture is the
  DEVICE_PENDING leg by design — the protocol and the
  evaluation are ready for it)
- C 10/10 — the algorithm bodies inherited (C01-C05, C07, C08,
  C10) + the coverage/sigma layer this round (C06, C09); the
  whole queue experiment-isolated by red line
- D 15/15 — the full pipeline self-implemented (D03-D13) +
  the audit/gates (D01, D02, D14, D15's test half); the
  real-sample evaluation is the review gate the reports name
- E 12/15 — the quality assists, the enhancements, the
  parsers (E03-E12); E01/E02's licensed corpus and E14's
  Vision source and E15's real evaluation are the named
  DEVICE/REVIEW legs
- F 2/10 — F01/F02 the threshold quantification; F03-F10
  remain the F-queue's residue (the account-gated attestation
  legs and the V2 review stay unchanged from breakthrough-01's
  findings)
- G 8/10 — G01-G05, G09, G10 done; G06-G08 (the six-report
  binding, the PDF render source, the orientation/font legs)
  are the Apple-side render legs (XCODE_PENDING by nature)
- H 10/10 — CLOSED (H01-H09 + the H10 driver leg; every
  extreme-scene leg over a real engine or a live server)
- I 5/10 — I08 done + the running audit's verified chains
  (the four mandated reports carry the exact state); I06's
  remaining UI-write paths, I09's polish, I10's XCUITest are
  the post-P0 legs
- J 8/10 — J01-J09 done (the full regressions, the clean
  clone, the SBOM, the register, the matrix); J10 below

## The mandated distinction (the report's requirement)

SOLVED (with real execution evidence): the receipt
pathologies (#44/#45), the session-expiry recovery (#47), the
double restart, the conflict decisions over live HTTP
(#41/#42/#43), the >4GB ZIP64 legs over real artifacts
(#38/#39), the streaming export, the evidence export the W018
verifier PASSES, the three-mode uncertainty models, the
registration pipeline over synthetic scenes.

ALGORITHM-VERIFIED ONLY (never product-included on this
evidence): the B uncertainty layer, the D registration chain,
the E parsing layer — the four mandated reports carry the
exact lines.

SOURCE-READY, DEVICE-PENDING: the SE signature path, the
camera bytes, the Vision OCR source, the calibration CSV
capture.

NOT ENTERING THE PRODUCT: the experiment walls in full — the
isolation holds until the real-sample evaluations clear.

FIRST-RELEASE BLOCKING: the environmental gates alone (the
account, the Xcode compile, the hardware) — R-02-10 in the
register, the P0-P5 matrix the checklist.

## Fixed SHAs (the round's thirteen)

`a28fcdc` A-audit + H01/H02/H10 · `c742f48` I08 ·
`4f60405` docs · `aa8254f` F01/F02 + G03/G04/G09 ·
`97aa55f` H03 (#37) · `c37c270` G01/G02 (#38/#39) ·
`3cba00d` H04 (#41/#42/#43) · `e07f964` docs ·
`8b01593` perf + H05 · `3539e90` H06 + G05 (#44/#45/#46) ·
`ca84518` H07/H08 (#47) · `8dee0f6` B02-B20 ·
`c324bb3` D03-D13 · `a798a4c` E03-E12 · `b7ea573` C06/C09 ·
`c28b5d2` the four reports (+ the J-line freeze commit)

Frozen historical tags unchanged. No main merges, no force
pushes. The RC2 candidate: WINDOWS-TECHNICAL-BREAKTHROUGH-RC2
at the freeze commit — NOT an App Store release, NOT an iOS
device acceptance; the Mac matrix P0-P5 is the checklist.

## A — the independent audit (A01..A10, DONE)

docs/management/windows/BREAKTHROUGH-02-AUDIT-A.md carries the
verdicts, every one cited from a real grep/parse at `1cf2c63`:
A04/A05/A06/A08 VERIFIED in the real product paths (the journal
in the pipeline+commit+boot; the harness's mirror-not-share
caveat recorded; the 10-line V1.1 payload live in the signing
path; the D10 clients on the product transport type); A07: no
historical record is re-signed or rewritten. A03 classifies all
32 defects. **A09 found the round's real gap** — ZIP64 and the
package layer had zero app wiring — and I08 closed it the same
session. A10: the "zero code blockers" claim never extended past
the audit's own findings — the gap was found because the audit
looked.

## H — multi-device conflict extremes (H01/H02/H10, DONE for this batch)

Over the D10 live-server harness, real HTTP, the server's own
database re-read:
- **Defect #33 (the owner model)**: the first design assumed two
  devices share a project; the server's ownership is per
  enrollment token, so a second device's edit is owner-isolated
  (a 404-class refusal, not a revision conflict). The REAL
  concurrent-edit shape is one device's offline backlog: two
  edits from the same base.
- **H01**: the backlog's fresh edit applies (revision → 2, the
  name lands server-side); the stale edit is refused with the
  typed `revision_conflict` and parks in the client's conflict
  queue — never a silent overwrite, never dropped (both recorded
  in the server's ledger).
- **H02**: the backlog vs the archive — the archive applies
  first, the offline edit then hits the immutable state and is
  refused with the typed `project_archived` (a DISTINCT code —
  the pytest leg asserts the two codes verbatim).
- H03..H09 (role CAS, bulk backlog, duplicate/late receipts,
  upload interruption, double restart, cursor faults) queue next
  on the same harness.

## I — the product integration (I08, DONE for this batch)

The A09 gap closed end-to-end:
- **EvidencePackExporter** (WorkCamSync): the W018 layout
  verbatim (package.json + photos/ + manifests/), the ZIP layer
  by entry count (classic below 0x10000; ZIP64 proven at 34k+
  records in the boundary test).
- **The signed-record red line**: a record without a signature
  REFUSES at export (`ExportProblem.unsignedRecord`) — the first
  design (an "honest unsigned manifest") was corrected the
  moment the independent verifier judged the real bytes: the
  SignatureManifest contract requires the signature; the honest
  surface is the refusal.
- **THE INDEPENDENT VERIFICATION**: the W018 CLI — the product's
  public verifier — reads the ACTUAL Swift-exported package:
  **1 passed | 0 failed | 0 corrupt | exit 0**, L2's real ECDSA
  verification green over the canonical re-build. Three fixture
  defects found by that verifier on the way (the BOM; the
  photo-hash mismatch; the record_id binding) — each proof the
  verifier judges bytes, not intentions.
- **The app wiring**: ReportHomeView's Evidence Export section
  (the per-photo honest refusals: missing original, missing
  signed manifest); ProductAssembly.evidenceManifest(photoID:)
  builds the record's SignatureManifest from the evidence_meta
  row + the device key's public half — absent without the SE,
  the export refuses (the on-device signature path stays
  XCODE_PENDING, the wiring is complete).

## Fixed SHAs

- `a28fcdc` feat(breakthrough-02 A-audit + H01/H02/H10)
- `c742f48` feat(breakthrough-02 I08)
- `4f60405` docs(breakthrough-02) the interim report
- `aa8254f` feat(breakthrough-02 F01/F02 + G03/G04/G09)
- `97aa55f` feat(breakthrough-02 H03 + defect #37)
- `c37c270` feat(breakthrough-02 G01/G02 + defects #38/#39)
- `3cba00d` feat(breakthrough-02 H04 + defects #41/#42/#43)
- `e07f964` docs(breakthrough-02) the session refresh
- `8b01593` perf(breakthrough-02) G01/G02 freshness + H05
- `3539e90` feat(breakthrough-02 H06 + G05 + defects #44/#45/#46)
- `ca84518` feat(breakthrough-02 H07 + H08 + defect #47)

Frozen tags unchanged. No main merges, no force pushes.

## The session's additions (beyond the first interim)

### H06 + G05 — the fault matrix, found by its own tests

H06 (the receipt pathologies): DEFECT #44 — a PARTIAL reply left
the unreceipted ops wedged in .sending forever (no verdict =
nothing happened: back to pending with the receipt_missing
evidence and the anti-spin backoff); DEFECT #45 — a duplicated
receipt id was a FATAL crash (Dictionary(uniqueKeysWithValues:)
traps; the verdict map is now a fold). Reordered receipts and
stray unknown ids hold. G05 (the export interruption): the
interrupted export has no EOCD (the honest incomplete file);
DEFECT #46 — a provider that never ends wrote the disk for 566
SECONDS and died on ENOSPC (the declared size is now a CEILING:
the first chunk past it refuses in 13ms). The incident's honest
record: one source file was zeroed by a failed tool write; git
checkout restored it byte-exact — no work lost. The vector-mirror
drift (found during the recovery audit): the regeneration now
writes BOTH the canonical file and the Swift bundle's mirror
(its own comment always said "for Swift"; the pair is
fc-clean).

### H07 + H08 — the expiry recovery and the double restart

H07 (DEFECT #47): an expired server session left the
bookkeeping id in place forever — every retry hit the dead id.
The policy (UploadRecovery: the 404/410/not-found family, the
echo mismatch deliberately distinct) + the App wiring (an
expired resume clears the corpse and starts a FRESH session on
the same attempt). H08 (the server half of the double restart,
over a REAL database): the killed-and-relaunched server holds
every acknowledged fact, the CREATE replay returns the stored
receipt as duplicate (never a re-execution), the CAS gate
resumes at the exact revision, the database rows prove it. The
client half is the engine suite's own ground (C17 + H05) —
cited, not re-counted.

## The session's additions (beyond the first interim)

### G01/G02 — the >4GB legs, REAL bytes

G01: ONE entry of 4,294,971,392 bytes (4GiB + 4KiB — over the
32-bit SIZE boundary); G02: five ~1050MiB entries with the last
starting past 4GiB (over the OFFSET boundary). Both as REAL
chunk streams to REAL files (4.0GB + 5.5GB artifacts; peak
memory one 1MiB chunk; incremental CRC over every byte). The
INDEPENDENT reader (Python zipfile) opens both: the full-stream
CRC clean over all 9.5GB, the pattern spot-checks byte-exact.
DEFECT #38: the extra field was written inside the fixed header
(reordered to name-then-extra in both the local header and the
CD row — 'Corrupt extra field 7469' was the reader's verdict).
DEFECT #39: the ZIP64 extra is a POSITIONAL consume sequence —
writing the full (usize, csize, offset) triple while the size
fields carry real values made the reader consume the SIZE as
the OFFSET (the overlap guard flagged it); the fix writes
EXACTLY the overflowed fields. G01's all-placeholder path had
masked it — only the second, differently-shaped artifact could
expose it.

### H04 — the three user decisions, closed over the live server

keepLocal / takeServer / manualMerge end-to-end: the stale edit
parks, the decision executes, the server's own database carries
the terminal truth (the name reaching "Merged by hand" at
revision 4; takeServer's edit absent everywhere; the queue
ending empty). Three defects found — each meaning the decisions
had NEVER executed against a real server: #41 the CAS verdicts
never reached the client (WireError had no details; now
normalized into the durable message); #42 the resubmission
stamped only base_revision — the server's CAS field is
expected_revision (every resubmission died as invalid_payload);
#43 the resubmission REUSED the operation id — the idempotency
ledger keys on it (the changed payload under the same id is the
typed op_id_conflict; the resubmission now carries a FRESH id
and the original closes acknowledged with the successor named
— the audit chain survives).

## The session's additions (beyond the first interim)

### F01/F02 — the wall-clock threshold, quantified

The 30s default's applicability with NUMBERS: the only unbounded
legitimate deviation source is the kernel slew (500ppm — a
full-rate slew needs 16.7h to cross 30s, and a clock that far
adrift was already visible at the anchor); the NTP step stays
under the 1s panic bound; the leap-second smear is ~11.6ppm
(~1s/day — the first draft's 500ppm smear arithmetic was wrong
and the test caught it); DST never touches epoch. THE HONEST
FALSE-NEGATIVE BOUND SHIPS WITH THE NUMBER at every candidate
threshold (10/30/60/120s): an edit shorter than the threshold is
UNDETECTABLE. Cross-language: Swift 5/5 + Python 4/4, the
arithmetic exact on both.

### G03/G04/G09 — the streaming export

THE REAL DEFECT (found by the I08 work): the in-memory writers
held the WHOLE archive resident. StreamingZipArchive writes
each entry to the handle AS IT COMES — the peak memory is ONE
photo + the central-directory rows; the exporter's product path
now streams. The stress legs (times REPORTED, invariants
asserted): 100x512KB / 500x512KB / 1000x1MB — and the
INDEPENDENT reader opens the 1GB artifact (2001 entries, CRC
clean, the spot bytes identical, 1.4s). Defect #36: JSONEncoder
on this runtime emits container-order keys — the package
manifest is now sortedKeys-deterministic.

### H03 + defect #37 — the photo-role race and the bridge bug it caught

The remediation photo-role CAS race (two photos drafted for the
same 'before' slot): the fresh link takes it, the stale one is
refused with the typed photo_role_conflict and parks. THE RACE
CAUGHT A PRODUCT BUG: the F10 id-bridge read server ids through
a priority chain — the photo receipt carries BOTH the photo's
id and its project's, so every photo's id_map row recorded the
PROJECT id. The bridge now selects the key BY ENTITY TYPE; the
server's photo_role_conflict joined the engine's conflict
classifier (the stale link parks as a conflict the user decides,
never a failed-retry loop). The server semantics found on the
way: a same-photo re-link is the server's IDEMPOTENT no-op —
the race needs a DIFFERENT photo fighting the taken slot.

## Next in line (the queue's order)

F07/F08 (key rotation, chain truncation), G01/G02 (the >4GB
legs), G07/G08 (the PDF render source), H04..H09 (the remaining
fault legs on the same harness), B/D/E (the second-phase walls),
C (volume experiments), J (the final regressions + the RC2
freeze).
