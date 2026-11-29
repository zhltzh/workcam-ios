# PRODUCT-MARATHON-01 A08 — Product-Integration Audit

2026-11-29 · the audit the task sheet demanded: are our modules
in the PRODUCT, or only in experiment directories?

## The verdict before this marathon

**WorkCamCore (8 targets, 288 tests) was NOT in the app AT ALL.**
The inherited Xcode project (Mac KEY-03 @ 9c7cfd7) referenced
zero Swift packages - no `packageReferences`, no
`packageProductDependencies`, and no App source file imported
`WorkCamModels`/`WorkCamSync`/any core module. Every screen the
prototype showed was built on app-local types. The technical
components were real and tested - but as far as the PRODUCT was
concerned, they did not exist.

The same held for every techlab module (registration, OCR
contract, text index, flatness, provenance, associations,
image-eval): backend-tested, product-absent. That is exactly why
this marathon exists.

## What this marathon's first batch changed (the integration
is now REAL, named file by file)

| Component (from) | Product caller (new Windows-owned file) | Status |
|---|---|---|
| WorkCamCore package (swift/WorkCamCore) | `WorkCam.xcodeproj/project.pbxproj` - XCLocalSwiftPackageReference + 6 product dependencies (Models/Sync/Evidence/Time/Geometry/Location) | WIRED - XCODE_PENDING: Xcode performs the resolution |
| ServiceRegistry / Memory repos / OutboxEngine / ExponentialBackoff / MutableClock / SystemUUIDProvider (WorkCamSync C03/C14/B01) | `App/ProductAssembly.swift` - the app's DI assembly: repositories, the offline-first outbox, injectable clocks/uuids | SOURCES WRITTEN against the real APIs (the 288-suite signatures) |
| ProjectRecord / PhotoRecord / OfflineState / FeatureGate (WorkCamModels C02/C13) | `App/AppState.swift` - the unified state store: projects, active selection, location hierarchy, offline state | SOURCES WRITTEN |
| CaptureContext + validateForSigning (WorkCamModels, TM-05 C02) | `App/CaptureCoordinator.swift` - the capture transaction: context validation -> photo record -> outbox queue op (offline-first) | SOURCES WRITTEN; the V2 candidate correctly absent (FeatureFlags.evidenceV2Candidate = false) |
| The stable/candidate boundary (v2 / registration / scene / flatness / OCR / enterprise) | `App/FeatureFlags.swift` - every experimental capability default-OFF with its review state documented inline | SOURCES WRITTEN |
| Tab-first field UX (B04) | `App/AppShell.swift` - Shoot/Jobs/Report/Setup shell with a11y ids, ready for the C/D/I/K screens | SOURCES WRITTEN |

## What remains product-absent (honest list, tracked in the
matrix)

- All techlab Python modules (registration PoC, OCR contract,
  text index, flatness, provenance, associations, image-eval):
  they are BACKEND capabilities; product adoption means writing
  Swift call sites against WorkCamCore equivalents - queued in
  F/G/H.
- The Mac-owned prototype files (ContentView, EvidenceStore,
  CaptureStore, SyncOutbox...) still carry their own parallel
  implementations. Policy per the task sheet: Windows does NOT
  overwrite Mac's committed files; new product files adopt
  WorkCamCore, and Mac decides the cutover per screen during
  acceptance.
- XCUITests, device scripts: M queue.
