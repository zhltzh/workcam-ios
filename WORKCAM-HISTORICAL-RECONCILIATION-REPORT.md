# WORKCAM HISTORICAL RECONCILIATION REPORT

The FINAL-MARATHON-03 A queue's finding: the 200-item
PRODUCT-MARATHON-02 matrix's 123 NOT_STARTED was STALE - the
breakthrough-01/02 rounds did the work without writing this
matrix back. The automated reconciliation
(backend/tools/reconcile_matrix.py, committed this session)
promoted each item ONLY with per-item evidence.

## The tally

- 54 items promoted: 21 → 56 DESKTOP_VERIFIED (35 new),
  48 → 67 SOURCE_IMPLEMENTED (19 new); 123 → 69 NOT_STARTED.
- Every promotion cites its evidence in the matrix row itself
  (the `reconciled_at` + `reconciliation_evidence` fields):
  the fixed SHA, the test-suite name that ran green at the
  freeze, or the file:line probe.

## The evidence classes (the discipline held)

- DESKTOP_VERIFIED promotions name a REAL Windows execution:
  the engine suites (RealSQLiteStoreTests' legs), the
  live-server suites (H03/D10/H04's pytest legs), the
  independent-reader legs (J16/J17/G01/G02), the stress legs
  (J19/HundredK), the fault matrices (G05/H06-H08/L10-L14).
- SOURCE_IMPLEMENTED promotions name the real file that
  carries the work and its Apple-side remainder
  (XCODE_PENDING/DEVICE_PENDING by nature - the ARKit
  sources, the Vision source, the UIKit render legs).
- NOTHING was promoted on a name match alone; the script's
  RULES table is the auditable mapping (54 hand-written
  evidence lines, reviewable line by line).

## The 69 real residues (the next work's truth)

The remaining NOT_STARTED items are the REAL gaps:
the D queue's six-report bindings (D02-D07), the J queue's
report-chain legs, the B queue's UI deep-polish, the E
queue's performance legs (L02-L08's 10k-photo family), the
M/F commercial candidates, the N queue's Mac-side scripts.
The queues' details live in the FINAL-MARATHON-03-QUEUE.md.

## The reconciliation's own verification

The matrix's post-run distribution: 56 DV / 67 SI / 8 IP /
69 NS = 200 (the JSON parses; the id set stays unique - the
script mutates states only, never adds or drops rows).
