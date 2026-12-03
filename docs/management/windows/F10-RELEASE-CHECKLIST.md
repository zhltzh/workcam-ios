# F10 — the post-account-approval release checklist

The Apple developer account is still pending. NOTHING in this file
runs before the approval lands; it exists so the approval day has
a complete, honest, pre-reviewed path. No pricing, no submission,
no TestFlight claim exists today.

## Phase A - account approval day (ACCOUNT_PENDING today)

1. Accept the Developer Program License Agreement (the agent
   account holder signs; the team roster is the org's call).
2. Generate the App ID (bundle id per AppShell's current signing
   settings - confirm in Xcode's Signing & Capabilities, which is
   Mac-only territory).
3. No entitlement additions: the app's Info.plist requests
   CAMERA + LOCATION ONLY (the F08 privacy policy states exactly
   this; adding any permission would falsify the published
   policy - the review gate is the PRIVACY-POLICY-EN.md
   cross-check).
4. Certificates: the standard development + distribution chain.
   NO signing secrets ever enter the repo (the red line).

## Phase B - the first real-device verification (the honest tier)

5. Run the seven-line intake: `bash handoff/mac-ready/
   mac-product-intake.sh` - all seven STEP lines must PASS.
6. The ten-item device acceptance: docs/mac/TM55-HANDOFF.md
   section F - each item records its own verdict; DEVICE_PENDING
   today is the honest state and this checklist flips it only on
   real execution.
7. The LiDAR legs specifically: the depth-detector gates
   (G02-G05) were verified on SYNTHETIC rows only - no real-device
   accuracy claim exists until a real capture set lands, and the
   UI's "geometric, not accuracy-certified" label stays until the
   G09 calibration tool ships.

## Phase C - the release candidate mechanics

8. Build the Release configuration (unsigned is fine for the
   internal track; the App Store submission uses Apple's
   distribution signing - Mac's call, recorded in the build log).
9. Re-run the K08 gates at the frozen SHA: the OSV/SBOM scan
   (needs the local proxy), the license inventory, and the
   clean-clone reproducible build (K07).
10. App Attest: the capability stays OUT until the I11 dual-key
    candidate passes its protocol review - no ATTESTED claim ever
    ships from synthetic vectors (the schema's unstorable rule
    enforces it server-side already).

## Phase D - the listing + the submission (the human gates)

11. The listing copy: docs/APP-STORE-LISTING-EN.md (F09,
    REVIEW_REQUIRED today) - the screenshot set gets produced on
    the Mac per the listing's plan; the keywords stay as drafted.
12. The privacy declaration in App Store Connect must match the
    published PRIVACY-POLICY-EN.md verbatim in substance:
    camera + location, no third-party data sharing, local-by-
    default, the SE key never leaves the device.
13. Pricing: NO decision made (the task sheet forbids unilateral
    pricing). Free tier stays the only default entitlement; Pro/
    Team StoreKit products get created only after a product
    review names them and their prices.
14. Submission + review timeline: reported back, never estimated
    forward. If rejected: the rejection reason joins the risk
    register; nothing gets resubmitted without the fix verified
    through the same gates.

## The standing red lines through every phase

- Never submit an XCODE_PENDING claim as a shipped feature.
- Never let an unsigned build count as device evidence.
- Never add a dependency, entitlement, or permission without the
  implemented requirement behind it (AGENTS.md).
- The candidate freeze (K10, WINDOWS-FINAL-MARATHON-RC3) is a
  SOURCE candidate: it states that the Windows-tier work is
  captured at a SHA, not that the product shipped.
