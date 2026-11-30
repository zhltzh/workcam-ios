# WORKCAM — Apple Account Pending Checklist

The developer account is still in Apple's approval queue. NOTHING
below was done without it; everything Windows could do without it
is already in the branch. This file is the shortest honest path
once the account lands.

## What the account unlocks (and nothing else is waiting on)

1. Signing identity + provisioning (the app builds unsigned today;
   the WorkCamCore package + the 43 app files are parse-gated and
   compile-predicted)
2. Capabilities: Keychain sharing off; Secure Enclave (P256 key
   creation/signing via CryptoKit SecureEnclave.P256) — the
   PhotoSigningKeyManager source is ready; App Attest entitlement
3. App Store Connect: bundle id registration, TestFlight
4. StoreKit 2: real product ids + sandbox purchases (the
   StoreKit2Adapter source exists at Features/Commerce/
   PlanSettings.swift:29 — NO product is created, NO price chosen;
   Free stays the only default entitlement)
5. Device push / background URL session behaviors on real hardware

## The shortest post-approval path (one sitting)

1. Xcode: open the project, build Debug → run the WorkCamCoreTests
   suite (341 tests, predicted green) on simulator
2. Fix what only a real compile can reveal (the parse gate says
   none expected, but Swift 6 concurrency warnings were
   inventoried in N05 — NSLock-in-async patterns may tighten)
3. On device: capture one photo → verify Documents/WorkCam.sqlite3
   (photos row + evidence_meta signature_der + outbox op committed
   in ONE transaction — the C16 contract)
4. App Attest: enroll, attest, run the E15 tamper suite on device
5. TestFlight upload (internal testers only; no public release —
   publishing is a human decision, never automated)

## Red lines that still hold after approval

- No real purchase enabled without an explicit product decision
- No price decided by the agent
- No store submission without the user's explicit go
- No claim of DEVICE_VERIFIED until the device actually ran it
- Free remains the only default tier; Pro/Team copy stays
  "design candidates - no purchase is active in this build"
