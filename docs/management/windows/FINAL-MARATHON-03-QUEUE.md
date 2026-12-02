# WORKCAM FINAL-MARATHON-03 — Queue (150 items)

Branch `dev/windows-final-marathon-03` (from the frozen RC2
candidate `9c53374` + the `WINDOWS-TECHNICAL-BREAKTHROUGH-RC2`
tag). The night's mandate: the matrix reconciliation, the
product residues Windows can close, and the RC3 candidate.

## A — the historical reconciliation (10)

A01-A10: the automated reconciliation ran FIRST
(backend/tools/reconcile_matrix.py): 54 items promoted WITH
per-item evidence (the fixed SHAs, the test names, the file
probes); 69 remain NOT_STARTED as REAL gaps. The report
WORKCAM-HISTORICAL-RECONCILIATION-REPORT.md carries the detail.

## C — the annotation editor's REAL persistence (15)

C11 DONE this session: the v8 schema (the annotations table,
three ladders in lockstep: LocalDatabase + the package twin +
the Python mirror 9/9), SQLiteAnnotationRepository (the (u,v)
JSON round-trip), the editor's save wired to the REAL write
(the delete-all + reinsert with the session's revision), the
C12 reopen restore, the C15 engine test (17/17: the round-trip,
the kind CHECK, the original-digest UNTOUCHED red line, the
restart). C08/C09's Undo/Redo buttons: the UndoStack exists in
the editor - the wiring check is the C-queue's residue test.

## D — the six report types (15)

D01's audit: the layout engine + the file commit are verified
(J19/J20 inherited); the six types' field bindings and the
actual UIKit render chain are this queue's work.

## B/E/F/G/H/I/J/K — the residues per the task sheet

The 69 real NOT_STARTED items map into these queues; each
closes with the same discipline: evidence or honest state.
