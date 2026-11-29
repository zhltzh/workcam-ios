# FINAL J10 — The Generic-Swift Delivery Record & UI Reference

2026-11-29 · the complete list of what Windows ships as real,
tested Swift code, and the honest boundary with Mac's UI work.

## The delivered Swift surface (WorkCamCore, 8 targets, 288 tests)

| Target | Contents | Tests |
|---|---|---|
| WorkCamGeometry | 3D math, annotations, camera intrinsics (EXIF 8 orientations), plane fitting, volumes | golden vectors + annotation suites |
| WorkCamModels | business rules (checklists/issues/required-evidence), CaptureContext, LocationModel, OCRReference, AttestationDisplay, Entitlements, StoreAdapter, DataPortability, CompareReference (canImport-gated), DesignTokens (gated), Availability/FeatureGate | the business + capture + attest + entitlement suites |
| WorkCamEvidence | evidence models, JSONValue (the dynamic JSON type), canonical payload builder | canonical suites |
| WorkCamSync | OutboxEngine, FieldDiff, ConflictResolution, SyncRecovery, SyncBookkeeping, Repository+DI, AtomicFile, TransactionalStore, SyncScheduler, APIClient, IntentAndImport | the sync suites (B/C/F queues) |
| WorkCamTime | TimeEstimate, TimezoneIsolation | time suites |
| WorkCamLocation | LocationQuality | quality cases |
| WorkCamEnterprise | roles, invitations, audit, sharing, branding, backup, tenant gate — QUARANTINED EXPERIMENTAL | 37 tests (never in RC4) |
| Test resources | geometry + capture + cross-language-signature + serialization vectors | copied verbatim from test-vectors/ |

## Zero-dependency guarantee

No external packages. Verified by the J02 gate (any
`.package(...)` fails the check). Mac adds WorkCamCore to Xcode
and it builds — that is the entire dependency story.

## The UI reference (what Mac renders, Windows specified)

- **State contracts** (not pixels): the SwiftUI reference files
  are `#if canImport(SwiftUI)`-gated compilable specifications —
  CompareView (alignment-proposal-then-accept session model),
  SettingsReference (honest footer copy), SyncCenterReference
  (queue-and-drain copy), CameraAndProjectsReference,
  DesignTokens (Field Pro palette, AA-checked).
- **Design tokens**: generated from the design-system JSON via
  `tools/gen_design_system.py`; WCAG AA 141/141 was verified on
  this palette (inherited evidence).
- **Accessibility ids** pinned on every reference control
  (`measurementCard_*`, `compareModePicker`,
  `compareAcceptProposal`, ...).
- **Honest-copy rules**: the glossary gate
  (`tools/ui_glossary_check.py`, 171 literals, zero violations)
  bans marketing words; the trust-label ordering is fixed in
  DesignTokens (`evidence_status.order`).

## The boundary (unchanged division of labor)

Windows does NOT write Mac's production SwiftUI screens, touch
ContentView.swift / WorkCamAPI.swift / Evidence.swift (Mac's
files), or claim any device execution. Mac owns: AVFoundation
capture, Core Location acquisition, Secure Enclave, App Attest
client, ARKit/LiDAR, Xcode, the real UI. Everything above is
"adopt, don't reimplement" — with vectors to prove equivalence.
