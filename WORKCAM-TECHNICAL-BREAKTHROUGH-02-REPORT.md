# WORKCAM TECHNICAL-BREAKTHROUGH-02 — Report (interim)

Branch `dev/windows-technical-breakthrough-02` (from the fixed
baseline `1cf2c63`), pushed through `c742f48`. The first-phase
deliverables hold; this round adds the A-audit, the H10 conflict
end-to-end, and the I08 product wiring + its independent
verification. Swift 404/0 (+6 over the baseline), the Python
full regression in flight at press time.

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

Frozen tags unchanged. No main merges, no force pushes.

## Next in line (the queue's order)

F (the wall-guard threshold analysis, the V2 review), G (the
4GB legs + the PDF render source), B/D/E (LiDAR, registration,
OCR — the second-phase walls), C (volume experiments), J (the
final regressions + the RC2 freeze).
