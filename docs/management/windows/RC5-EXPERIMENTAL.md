# RC5 Experimental Candidate — Definition (TM-04 J09)

Status: DEFINITION (2026-11-28) · RC5 is **NOT a release** and not
a scheduled product. It is the named pool for capabilities that
passed isolated verification but require a product review (or a
device-acceptance pass) before any contact with the stable line.

Parent freeze: RC4 candidate `01a70c3` (see RC4-CANDIDATE.md).
Rule: **nothing in this document may leak into RC4/RC3 or the
single-user product without the named review.** The isolation is
enforced mechanically (quality-gate isolation check + the
WorkCamEnterprise target boundary + techlab quarantine).

## The RC5 pool

| Capability | Verified state (Windows) | What it still needs (the promotion gate) |
|---|---|---|
| **Enterprise reserve** — role matrix, team bookkeeping, invitations, audit journal, share grants, org branding, org backup/portability, tenant-isolation gate (H02–H10) | 37 tests green on the real Windows toolchain (`WorkCamEnterprise` target, 0.4.0-rc4-candidate.1) | (1) A product decision that enterprise exists at all; (2) server-side enforcement plan (the models are contracts, the backend is single-owner today); (3) legal/privacy review of member-id storage; (4) cross-tenant e2e tests against a REAL multi-tenant deployment — not just the model gate |
| **Image auto-registration** (E07, `pc+ncc/1`) | 19 tests: known shifts ≤0.5px incl. brightness/noise; named refusals for uncorrelated/rotated/flat/tiny/color | (1) Real-photo validation (Mac device pass on Before/After pairs); (2) phase-2 review — OpenCV ECC (Apache-2.0) is the documented fallback if phase-1 accuracy fails on real photos; (3) product copy review: it is a convenience, never a repair-verification claim |
| **OCR labeling** (E09 contract) | contract + confirmation machine 9/9 Swift + 11 Python + 108 synthetic samples (zero scraped content) | (1) Apple Vision recognition-accuracy pass on the sample set, per taxonomy field, reported per-type (DEVICE side); (2) en-US-only scope confirmed; (3) UI integration review — confirmed text enters the search index ONLY via the B08 gate |
| **Before/After compare engine** (E08) | AlignmentSession 9/9: proposal pending-until-accepted, reject leaves unaligned, manual align direct | SwiftUI production view integration (Mac) — the state contract is fixed; the pixels are Mac's |
| **C2PA / RFC3161 / long-term signatures** (F10 experiments) | isolated PoCs verified (TSA 7, long-term 14, C2PA poc) | (1) Combined applicability report sign-off; (2) an explicit statement of what WorkCam claims (per-field trust display, never a unified trust score) reviewed by legal; (3) CA/TSA dependency decision — none of it auto-ships |
| **Multi-tenant architecture** (W028 PoC, 10 tests) | tenant isolation PoC on its own branch (NOT merged) | enterprise directive: never swaps the single-user system; needs the full H02–H10 promotion path first |
| **Storage quota / derived-cache strategy** (I04 pieces on the W025 line) | storage work verified on `dev/windows-b02-w025` (unmerged by design) | product decision on quota tiers + the I01 matrix alignment |

## Promotion procedure (any capability)

1. Named review request (DECISION_REQUIRED) with the exact test
   evidence cited from `TECH-MARATHON-04-STATUS.json`.
2. The isolation boundary for that module is REMOVED only in the
   same commit that adds its integration tests to the stable suite
   (no window where it is untested-but-wired).
3. Full gate + Swift suite + Python regression re-run on the
   result; the freeze candidate moves forward as a NEW SHA
   (RC4-candidate.2 style), the old freeze never rewrites.
4. Mac batch-delivery manifest re-pinned to the new version.

## What RC5 explicitly is NOT

- Not a release, not "RC5 beta", not a marketing name.
- Not a merge queue: capabilities promote INDIVIDUALLY, each with
  its own evidence; nothing promotes "because RC5 did".
- Not a place for XCODE_PENDING to hide: Apple-only execution still
  happens only on Mac, and Windows claims stay exactly as scoped.
