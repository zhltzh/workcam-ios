# WorkCam PRODUCT-MARATHON-01 — 150-item product development queue

Version: 2026-11-29 / ACTIVE
Owner: Windows session (PRODUCT line - the app itself)
Baseline: `dev/windows-final-rc2` HEAD `ec05d2f` (Python 2145/0,
TM-06 106/43/1) → product branch `dev/windows-product-rc1`
inheriting Mac KEY-03's committed app sources (9c7cfd7) verbatim.
Frozen: WINDOWS-FINAL-RC1 (`88c7a2e`) untouched.

**THE SHIFT THIS MARATHON MAKES**: from component delivery to
PRODUCT SOURCE. Windows now writes the app itself - SwiftUI
screens, AVFoundation/ARKit/Core Location/Secure Enclave/App
Attest/PDFKit/Vision/StoreKit 2 integration sources, ViewModels,
XCUITests - honestly labeled XCODE_PENDING/DEVICE_PENDING where
Apple tooling/hardware must confirm. Mac = compile, sign, install,
device acceptance (~10%).

## Queue map (per the task sheet)

- **A (10)** history & takeover audit — includes the honest
  finding that MAIN-DEVELOPMENT-01 does NOT exist in this repo
  (no branch/commit/doc - recorded, not invented), plus the
  product-integration audit of every techlab component.
- **B (15)** app architecture & component integration — pbxproj
  local-package wiring, AppAssembly DI, AppState, routing,
  FeatureFlag isolation, per-core adoption.
- **C (15)** professional camera — the shooter's first screen:
  session mgmt, lens/focus/meter, watermark preview, capture
  pipeline, permission/reset recovery, full-flow tests.
- **D (15)** projects & photos — creation/archive/search,
  location hierarchy, grids/filters/batch ops, timeline,
  offline text index, closed-loop tests.
- **E (15)** trusted evidence & security — double-key audit
  carryover, SE client sources, keychain, atomic capture save,
  V1.1/V2 lanes, honest trust display, attack tests.
- **F (15)** measurement — the measurement home, each interaction
  (distance/polyline/height/angle/slope/area/plane/flatness/
  volume candidates), ARKit/SceneDepth sources, provenance links,
  CSV tools.
- **G (10)** smart images — ImageCore product adoption, quality
  advisories, Vision OCR sources + human confirm, text search UI,
  registration + manual align, redaction, eval tools.
- **H (10)** inspections & remediation — tasks, checklists,
  defects, B/P/A, closure, the full inspection loop.
- **I (10)** reports — six report types, A4/Letter, preview,
  B/A report, measurement+trust report, branding, PDFKit share,
  ZIP64, stress + real samples.
- **J (10)** offline sync & data — offline-first architecture,
  atomic tx, outbox mgmt, conflicts, resume, cursors, backup,
  budgets, fault tests.
- **K (10)** UI & interaction polish — Field Pro system, English
  terms, camera home, visual hierarchy, trust display, states,
  dark/dynamic-type/accessibility, previews + visual checklist.
- **L (5)** commercialization candidates — entitlements,
  StoreKit 2 sources, privacy docs, store copy, roadmap.
- **M (10)** automation & Mac delivery — full tests, XCUITest
  sources, one-command intake + device acceptance scripts,
  xcresult tools, clean clone + gates, WINDOWS-PRODUCT-RC1.

## Execution order

A/B/E/J first, then C/D/K, then F/G/H/I, then L/M; M continuous.
Stable modules ship to Mac immediately.

## Non-negotiables

No fabricating compiles/device proofs/Apple attestation/OCR
accuracy/LiDAR data; no overwriting Mac's committed files
(inherited as-is; Windows adds NEW product files and edits only
its own); XCODE_PENDING/DEVICE_PENDING labels are mandatory;
originals immutable; no main merges/force pushes; candidates
(v2 protocol/registration/scene-classification/flatness/volume/
enterprise) stay behind FeatureFlags; every claim of "integrated"
must name the file that calls the component.
