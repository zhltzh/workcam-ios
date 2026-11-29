# NIGHT-FINAL-01 — Queue (180 items)

Version: 2026-11-29 20:33 onward / ACTIVE
Owner: Windows product session (continuous overnight run)
Branch: `dev/windows-night-final-rc1` from `fa36271`
(over overnight-rc2; every prior freeze tag untouched).

## Phase-1 results (this batch: A audit + C wire + G core)

| Area | The delivery | Verification |
|---|---|---|
| C02-C06/C17/C18 the missing sync wire | `URLSessionSyncTransport` (the backend's exact wire: POST /api/v1/sync/batch, operations[]/receipts, applied\|duplicate\|rejected; the C17 table: 401/403/409/429/5xx each a named policy, Retry-After clamped, NEVER 200==success) + `KeychainTokenStore` (device-only credential, rotate-on-save) + the boot wire-up (endpoint from UserDefaults, token from the Keychain, offline-first until configured) | XCODE_PENDING (URLSession/Security are Apple's); the contract matches the 2145-test backend |
| G02/G03/G05-G09 the ZIP core, for real | `ZipWriter` moved INTO WorkCamCore/WorkCamEvidence - Foundation-only so the Windows 6.4.3 toolchain REALLY compiles it; **7/7 tests REALLY executed**: CRC-32 golden vectors, signature layout, the G02 flag correction pinned (0x0800 = UTF-8 names; descriptor is 0x0008 and this writer uses neither - STORED with real sizes), UTF-8 filenames (Chinese), duplicate/empty guards, deterministic bytes | DESKTOP_VERIFIED on Windows - the task sheet's "verify actual Swift writer" requirement met; the app exporter now uses the SAME tested core (duplicate local struct deleted) |
| B/G carry | SQLite mirror suite + offline PDF + renderer remain from the overnight-02 batch; their states unchanged (Swift halves XCODE_PENDING, SQL/PDF semantics real-file-verified) | carried |

WorkCamCore: **295/0** (288 + 7 new ZipWriter tests, real
execution). Python baseline 2152/0 (full re-run at close).

## Queue map (per the task sheet, 180 tracked at close)
- **A (10)** history audits — the 9-defect ledger, the honest
  XCODE/DEVICE dependency table, dup-cleanup (the local Archive
  struct deleted this batch is exactly A09 in action)
- **B (15)** SQLite persistence — schema delivered overnight-02;
  the app-side SQLiteRepository swap is the remaining integration
- **C (20)** network/sync — transport + token store + boot wire
  DELIVERED this batch; chunked upload (C10/C11) rides the
  same transport next
- **D (15)** camera — real AV chain delivered overnight-02;
  D09-D11 (flash/grid/watermark preview) next
- **E (15)** evidence/security — the SE/Keychain/attest clients
  delivered earlier; device legs unchanged
- **F (15)** annotations — editor canvas delivered; F03/F04
  (multi-select + transform) next
- **G (20)** ZIP/PDF — **the core delivered this batch**;
  ZIP64 EOCD64 (G08) is a separate honestly-labeled capability
- **H (15)** ARKit/LiDAR — session source next
- **I (10)** OCR/Vision — flag stays OFF until the device pass
- **J (15)** UI polish — slices
- **K (10)** business scenarios — e2e flows next
- **L (10)** perf/security — standing suites + the new writer
- **M (10)** Mac delivery — intake extended with the RC1 freeze
  at close
