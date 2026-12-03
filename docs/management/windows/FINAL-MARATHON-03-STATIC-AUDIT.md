# FINAL-MARATHON-03 — K06 Swift Static Audit (Windows)

Branch `dev/windows-final-marathon-03`. Scope: every app-side Swift file
(App/, Core/, Features/, test-vectors/, Tests/UI) — 55 files, plus the
package covered separately by the 486/0 Windows suite run.

## 1. Syntax audit — 55/55 PARSE CLEAN

`swiftc -parse` per file (Swift 6.4.3, Windows MSVC x86_64).

**One real legacy defect found and fixed**: `test-vectors/crosslang/
TM02ProtocolVectorTests.swift` carried PYTHON-style unicode escapes
(`\u5de5`, `\u0301`, `\ud83d\udcf7`) inside its Swift string literals —
the generator `backend/tools/tm02_gen_vectors.py` used
`json.dumps(ensure_ascii=True)` for the Swift emission (the JSON side
correctly uses `ensure_ascii=False`). The file could never have compiled
on ANY platform; the header's "Mac MUST execute this file" was therefore
impossible. Fixed at the source:

- the generator now emits Swift-safe literals via a new `_swift_str()`
  (UTF-8 verbatim, Swift escapes only; ASCII payloads are byte-identical
  to the old output, so only the 3 unicode vectors changed);
- the three vector lines (dev-unicode 工程相机-设备-001, dev-combining
  U+0301, sweep-dev-emoji 📷 U+1F4F7) were rebuilt from the AUTHORITATIVE
  `tm02-protocol-vectors.json` payload text — the UTF-8 bytes the DER
  signatures cover are unchanged, so signature verification is untouched;
- the generator itself was NOT re-run (it generates a fresh key pair per
  run — a full regen would rotate every vector and pollute the parity
  baseline; the targeted fix keeps the JSON and the Swift file in
  lockstep with zero drift).

After the fix: 55/55 PARSE CLEAN.

## 2. Concurrency audit — no new defects

| Pattern | Files | Verdict |
|---|---|---|
| `@MainActor` on views/view-models | ProductAssembly, AVPhotoProvider, CameraSessionController, CameraView, MeasurementView, PlanSettings, LidarLabView, AppState, CaptureCoordinator | healthy: UI layer consistently actor-isolated |
| `Task { @MainActor in ... }` hops | camera callbacks (9 sites) | healthy: `@Sendable`/`@MainActor` closures declared at the call boundary |
| `DispatchQueue(label:)` serial queues | `camera.session`, `localdb.sqlite`, `com.workcam.camera` | healthy: dedicated serial queues for the AVCaptureSession and the SQLite handle |
| `NSLock` | PhotoByteUploader:66 `lock.lock(); defer { lock.unlock() }` inside a SYNCHRONOUS `chunk(at:size:)` | healthy: no lock spans an `await`; no async-context lock (the TM-04 warning class was package-side and stays contained there) |
| `@Sendable` closure contracts | CameraController callbacks, PhotoByteUploader tokenLoader | healthy: cross-thread boundaries carry explicit `@Sendable` |

No `nonisolated(unsafe)`, no unannotated global mutable state found in
the app side. The Swift-6-strict-concurrency warnings split two ways:
the app layer is clean; the PACKAGE sources still carry
`StoreAdapter.swift` NSLock-in-async-context warnings (123/129/141)
plus the known test-scaffolding mutable storage (ScriptedTransport /
FailingOnce) — all warnings today (language mode 5), all queued for
the cleanup pass; none span an `await` while held.

## 3. Apple API import distribution (architecture boundary check)

| Import | Count | Layer |
|---|---|---|
| Foundation | 23 | everywhere (portable core) |
| WorkCamModels / WorkCamSync / WorkCamGeometry / WorkCamEvidence | 28 / 21 / 2 / 2 | the portable package surface |
| SwiftUI | 26 | App/Features (XCODE_PENDING by design) |
| CryptoKit | 6 | evidence/signing layer (Apple crypto, no hand-rolled) |
| Security | 5 | Keychain layer |
| AVFoundation / UIKit / PDFKit | 4 / 4 / 3 | camera + render chains |
| SQLite3 | 3 | the direct C-API storage layer |
| ARKit / SceneKit / QuickLook / ImageIO / StoreKit / CoreLocation | 2 / 1 / 1 / 1 / 1 / 1 | feature islands |

Verdict: **the boundary holds** — every Apple-only import sits in
App/Core/Features (the XCODE_PENDING layer); the WorkCamCore package
itself remains Foundation-only (SwiftUI references carry
`#if canImport(SwiftUI)` gates from TM-04). No unexpected frameworks
(no Combine, no Network.framework, no third-party anything).

## 4. Honest limits

- `swiftc -parse` proves SYNTAX, not Xcode target membership, not
  device behavior; the Mac build remains the compile authority.
- This audit covers the FM-03 HEAD (77480b9) plus the K06 fixes in
  this commit; any file added later re-runs the same three legs.
