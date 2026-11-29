# FINAL B07 — Signing Checkpoints, External Anchoring Candidates & Truncation-Detection Limits

2026-11-29 · honest engineering statement about what a LOCAL
evidence chain can and cannot prove, and the candidate paths to
close the gap.

## What exists today (executable)

- **Signed chain substrate** (v1.1, live): `sequence_number` +
  `previous_record_hash` are INSIDE every signed payload — each
  record commits to its predecessor (C01 audit, tamper-proven).
- **Checkpoint structure** (`techlab/evidence_v2/merkle.py`):
  head + tail + record count + Merkle root over ordered digests
  (14 tests). `validate_order` refuses gaps as NAMED
  `missing_record` errors — a local re-read detects any deleted
  middle record instantly.

## The honest limit (why external anchoring exists as a candidate)

A local chain proves **internal consistency only**. If an
adversary deletes the LAST N records (chain TAIL truncation) and
re-presents the shorter chain, every remaining link still
validates — local verification CANNOT distinguish a complete
chain from a truncated prefix. This is not fixable by more local
math; it is the fundamental boundary of the medium. The
detection of TAIL truncation requires a commitment OUTSIDE the
device: an anchor whose timestamp predates the missing records.

## External anchoring candidates (all EXPERIMENTAL, all isolated)

| Candidate | What it commits | Status | Evidence |
|---|---|---|---|
| Server time-anchor receipts (W003) | batch digests to the server clock at receive time | LIVE (experimental service): anchor + verify suites in full pytest | the existing trusted path |
| RFC 3161 TSA | digest -> third-party timestamp token | PoC verified against a live TSA (7 tests) | `test_m03_d02_tsa.py` |
| C2PA manifest | content provenance claims | PoC delivered; applicability report pending sign-off | `tools/c2pa-poc/` |
| Long-term signature (LTV) | re-validation beyond cert expiry | isolated experiment (14 tests) | `test_m03_d03_long_term.py` |
| Merkle root publication | the checkpoint root itself published (e.g. hashed into an anchor receipt) | SUBSTRATE READY: `ChainInspector.checkpoint()` emits exactly the digest to publish; the publication channel is a product decision | `merkle.py` suite |

## The truncation-detection contract (for the product copy)

With ANY external anchor A over checkpoint C(n):
- records 1..n are provably non-truncatable relative to A
- truncation detection for records AFTER n is limited to the NEXT
  anchor — the window between anchors is the exposure
- MORE FREQUENT anchoring shrinks the window; it cannot eliminate
  it (and each anchor costs a network round-trip — the trade is
  the product's to set)

**Stated plainly**: local verification = internal consistency +
middle-deletion detection; tail-truncation immunity = external
anchor only. The verify UI must keep these claims separate
(the seven-claim discipline).
