# WORKCAM — Mac Device Validation Matrix

The Windows line's proof ends where hardware begins. This matrix
is the Mac gate's checklist — every item names what must run,
what evidence closes it, and the honest state it starts from.

## Legend

- **Starting state**: what the Windows line proved (real
  execution) or prepared (source, parse-gated).
- **Mac action**: the exact step that closes the item.
- **Evidence**: what gets recorded in docs/progress.md.

## P0 — the build gate (blocks everything below)

| # | Item | Starting state | Mac action | Evidence |
|---|---|---|---|---|
| 1 | WorkCamCore package build (Debug) | 398/0 on the Windows toolchain; predicted compile-clean | `xcodebuild -scheme WorkCamCore` or SPM build for iOS | build log, warnings diff |
| 2 | The 51-file app target build | `swiftc -parse` 51/51 CLEAN (defects #1-4 class caught here) | Full Xcode build, Debug | zero-error log |
| 3 | The 7 schema migrations on-device | v7 verified on the real engine (Windows winsqlite3 + the Python mirror) | Launch once; verify the schema_version=7 row | sqlite3 query output |

## P1 — the capture chain (the product's core claim)

| # | Item | Starting state | Mac action |
|---|---|---|---|
| 4 | Real AVCapturePhotoOutput bytes | AVPhotoProvider source complete (XCODE_PENDING) | Capture one photo; verify the JPEG/HEIF bytes reach the digest store |
| 5 | The capture transaction (v7 journal) | The four-stage REAL process-kill proof on Windows | Capture; kill the app mid-save; relaunch; the journal classifies (interrupted reported, never auto-deleted) |
| 6 | Secure Enclave signing | PhotoSigningKeyManager source complete; the V1.1 payload is the 10-line canonical form (defect #27 fixed + pinned) | Capture on a device WITH SE; verify evidence_meta's signatureDER; verify with tools/evidence-verifier |
| 7 | The wall-clock guard on-device | The cross-language vector suite green (Swift+Python) | Change the device time by an hour between anchor and capture; the verdict must read backJump with the deviation |

## P2 — the sync chain (D10's device half)

| # | Item | Starting state | Mac action |
|---|---|---|---|
| 8 | Enrollment on-device | The package enrollment client green against the live backend (D10) | Enroll a real device; the token lands in the Keychain |
| 9 | Chunked byte upload on-device | The 7/7 state-machine suite + the URLSession transport wired | Upload a real photo's bytes; the server's integrity endpoint confirms the digest |
| 10 | Background/foreground drain | The scenePhase wiring complete | Background the app with a pending queue; return; the drain runs |

## P3 — the reports chain

| # | Item | Starting state | Mac action |
|---|---|---|---|
| 11 | UIGraphicsPDFRenderer output | The layout core (J19 stress green) + the file commit (J20 green) | Generate a 50-photo report; open in Preview; verify %PDF + %%EOF + page count |
| 12 | ZIP64 >4GB payload leg | The count-boundary archive (65,537 entries) verified by an independent reader; the 64-bit size paths implemented | Export an archive with a >4GB payload on device; verify with Python zipfile |

## P4 — the account gate (ACCOUNT_PENDING)

| # | Item | The gate |
|---|---|---|
| 13 | TestFlight upload | The account approval |
| 14 | App Attest (real Apple servers) | The account + the entitlement; E11/E13's negative matrix runs against Apple, never simulated |
| 15 | StoreKit sandbox | The account; NO real product is created without an explicit product decision (Free stays the only tier) |

## P5 — BREAKTHROUGH-02's additions (the new legs the matrix carries)

| # | Item | The Windows line's proof | The Mac/device action |
|---|---|---|---|
| 16 | The v7 capture journal's on-device crash classification | CrashHarness's four kill stages (the real ExitProcess over a real SQLite) | Kill the app mid-capture ON DEVICE; relaunch; the journal classifies (interrupted reported, never auto-deleted) — same verdicts as the harness |
| 17 | The wall-clock guard's on-device verdicts | The cross-language vector suite (7 shared vectors, Swift+Python) | Change the device time by an hour between anchor and capture; the backJump verdict fires with the signed deviation |
| 18 | The evidence export on device (I08) | The W018 verifier PASSES the real Swift artifact (1 pkg / 0 failed / exit 0) | Export a project's evidence package; run tools/evidence-verifier on it — the same PASS expected with the SE signature live |
| 19 | The streaming export at photo scale | G09: 1000×1MB → the 1GB artifact, independent reader CRC-clean | Export a 500-photo project on device; verify memory stays bounded (one photo's worth) and the artifact opens |
| 20 | The >4GB legs on-device storage | G01/G02: the 4.0/5.5GB artifacts verified | ONLY IF the release claims >4GB exports on-device: repeat the boundary export to local storage (the simulator disk may not hold it — a device-leg decision at review) |
| 21 | The conflict decisions on the real server | H04 over the live backend (the server's own database asserted) | Enroll a device against the production-configured backend; produce a conflict; resolve keepLocal/takeServer — the server-side outcome matches H04 |
| 22 | The B-layer calibration capture | B19's CSV protocol + B20's per-mode evaluation (synthetic-verified) | Capture the calibration CSV on device (the tape/laser ground truth alongside); the per-mode profiles replace the candidate coefficients — the ONLY path to device numbers |

## Red lines that survive all of it

- No claim of DEVICE_VERIFIED until the device ran it.
- No APPLE_ATTESTED without real Apple servers.
- No purchase/pricing/submit decisions — human only.
- The audit NEVER deletes; the original + signature are NEVER touched.
- The experiment walls (B/D/E) NEVER enter the product surface on synthetic evidence alone — the real-sample evaluations (D15/E15/B19) precede them.
