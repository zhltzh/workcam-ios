# FINAL A09 — The Consolidated Honest Blockers List

2026-11-29 · every blocker with its owner, its reason and what
unblocks it. No status inflation: these items are NOT done and
this list says exactly why.

## True blockers (cannot be resolved from Windows)

| # | Item | State | Why blocked | Unblocks when |
|---|---|---|---|---|
| 1 | Docker deploy build | BLOCKED | No Docker Desktop on the Windows host; installing it or changing host security is out of scope by directive | A runtime exists (Mac or CI); the authored Dockerfile/compose + the ready script-level deploy test execute immediately |
| 2 | App Attest: Apple cert-chain verification | MAC_INTEGRATION_PENDING | Apple's App Attest root certificate deliberately does not live in this repo | The verifier holding the root (production deploy / Mac device pass) runs the chain step; our endpoint already records it under checks_deferred |
| 3 | App Attest: App ID check | MAC_INTEGRATION_PENDING | Requires the product's team_id/bundle_id — a product decision + Mac material | The ids are decided and supplied; one endpoint validation adds it |
| 4 | App Attest: full assertion-signature verification | MAC_INTEGRATION_PENDING | Requires real assertion payloads (authenticator data + client-data-hash structure) from a real device | Mac supplies real payloads during the device pass; counters/challenges are already live |
| 5 | OCR recognition accuracy numbers | DEVICE_PENDING | Recognition runs on-device via Apple Vision; Windows authored the contract + 108 synthetic samples and claims zero accuracy | Mac device pass reports per-field accuracy on the sample set |
| 6 | v2 protocol promotion | REVIEW_REQUIRED | Candidate by definition; promotion needs Mac + lead sign-off on the B10 package's five decision points | The review passes; promotion removes isolation in the same commit that adds stable tests |
| 7 | Real-device measurement accuracy | DEVICE_PENDING | No LiDAR/ARKit capture on Windows; synthetic rows prove math only | Mac calibration sessions fill the CSV template; analyze() reports the real numbers (small-sample flag governs quoting) |
| 8 | mac-intake one-command execution | MAC_INTEGRATION_PENDING | The script is delivered; its four PASS/FAIL lines exist only once Mac runs it | One Mac run of mac-intake-onecommand.sh |
| 9 | Wall/floor flatness experiment | NOT_STARTED | New algorithm work not yet scheduled; never inflated anywhere | A dedicated experiment day (it builds on the plane-fitting substrate) |
| 10 | Scene classification candidate | NOT_STARTED | New candidate; requires license + value review per the E-queue rules | The review approves a free/offline/commercially-clean approach |

## Cross-platform pending (by design, not blockers)

- SwiftUI reference views (5 files): canImport-gated,
  XCODE_PENDING forever on Windows; Mac compiles them. The A06
  static checker keeps the discipline green.
- WorkCamEnterprise: quarantined EXPERIMENTAL target — a product
  decision, not an engineering one.

## What is NOT on this list (and why)

Everything else in the 400-row ledger is DESKTOP_VERIFIED or
LIVE_HTTP_VERIFIED with executable evidence, or carries its named
continuation slice in the matrices. The capability registry
(CAPABILITY-REGISTRY.json) is the single deduplicated truth.
