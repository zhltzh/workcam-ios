# WorkCam PRODUCT-OVERNIGHT-01 — 120-item queue

Version: 2026-11-29 (overnight) / COMPLETE for this session
Owner: Windows product session (continuous overnight run)
Baseline: `dev/windows-product-rc1` from `8a26ea0`; the inherited
Mac KEY-03 app sources (9c7cfd7) verbatim; RC1 `88c7a2e` frozen.
The overnight goal: ship a COMPLETE Mac-compilable product source.

## Queues (per the task sheet)
- **A (10)** architecture + REAL component integration (incl.
  THE A04 fix: the app entry now boots the product shell)
- **B (10)** professional camera (shutter->pipeline chain,
  session lifecycle, destination sheet, honest states)
- **C (10)** trusted capture (SE key manager, Keychain,
  SHA-256+signing, atomic pipeline, App Attest client, trust UI)
- **D (10)** projects/photos (list/create/detail/grid/nav loop)
- **E (10)** annotations/defects (defect creation shipped; the
  annotation canvas is the queued next batch - models already in
  the 288-suite)
- **F (10)** measurement (the 4-mode UI over the REAL geometry
  engine; candidates stay flag-OFF)
- **G (10)** smart images (components + contracts shipped; app
  call sites queued behind the OCR DEVICE_PENDING flag)
- **H (10)** reports (six-type engine + PDFKit preview; the
  offline renderer is the stated next batch)
- **I (10)** sync/storage (the outbox integrated for real:
  pendingCount UI + syncNow drain + honest queue copy)
- **J (10)** UI/interaction (field-layout camera, hierarchy,
  states, English copy, a11y ids on every control)
- **K (10)** automation (288/0 re-verified; 4 XCUITest flows
  authored; the Xcode legs are PENDING by definition)
- **L (10)** Mac intake (mac-product-intake.sh: 7 precondition-
  checked steps; the morning acceptance doc carries the device
  list and the honest blockers)

## The honesty states used
SOURCE_IMPLEMENTED (source written + mounted) / IN_PROGRESS
(named slice) / XCODE_PENDING (Mac compiles) / DEVICE_PENDING
(real hardware). Nothing is called "accepted" without evidence.
