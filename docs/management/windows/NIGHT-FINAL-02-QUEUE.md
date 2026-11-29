# NIGHT-FINAL-02 — Queue (150 items)

Version: 2026-11-30 05:54 / ACTIVE
Branch: `dev/windows-night-final-rc2` from `544bcec`
(WINDOWS-PRODUCT-NIGHT-FINAL-RC1; every prior freeze untouched).
The mandate: REAL product integration - persistence, offline
reports, business closure, reliability - not new components.

## THE BREAKTHROUGH OF THIS BATCH: SQLite real binding ON WINDOWS

任务书 B03 说"优先尝试 Windows Swift 实际 SQLite 编译及链接……确实无法解决时交付完整绑定源码"。**答案是可以解决，而且已经解决**：

1. **Route discovery**: `C:\Windows\System32\winsqlite3.dll` — the OS-shipped SQLite (ctypes-verified symbol surface). The Windows SDK ships `winsqlite3.lib` (x64 import library). System components, zero third-party deps, zero license questions.
2. **The probe**: a standalone `swiftc + winsqlite3.lib` build created a REAL database file, ran prepared statements, bound parameters, read rows back, and proved CHECK-vocabulary enforcement — **PASS on the real toolchain**.
3. **The suite**: `RealSQLiteStoreTests` (6 tests) inside WorkCamCore — schema ladder on the real engine, project roundtrip via the SHARED `LocalSQL` statements + `LocalRowMappers`, FK enforcement, the B16 commit-order (photo→evidence→outbox land together), mid-transaction duplicate-PK rollback (B13), cursor + id_map surfaces (F10/F11).
4. **Two real API traps found and fixed**:
   - SQLite defaults `foreign_keys=OFF` **per connection** — the FK test lied until the PRAGMA went in (the mirror suite's `open_localdb` knew; the real-engine test forgot).
   - **THE B05 lesson**: `bind_text(destructor: nil)` = `SQLITE_STATIC` — SQLite keeps the CALLER's pointer. Swift string literals live in reused stack slots: the suite **passed alone by luck** and **failed in the full run** with truncated reads (`"pend"`, `"des"`). Fixed with `SQLITE_TRANSIENT` (28 binds). *The pattern "passes alone, fails in the suite" is the textbook SQLITE_STATIC signature* — now pinned in the test comments for Mac.

**Result: WorkCamCore 301/0** (295 + 6 real-SQLite). The first-release blocker #5 re-classifies: SQLite binding is no longer "source + hope for Mac" — it is **DESKTOP_VERIFIED on Windows**, with the app-side adapter (`SQLiteOutboxStore` + the shared `LocalStoreContract` in WorkCamSync) compiling the identical statements on Apple.

## Queue map (per the task sheet, 150 tracked)
- **A (10)** audits — the 9-defect ledger, blocker re-classification (this batch: #5), call-graph, stray-file cleanup executed.
- **B (15)** SQLite — **THE CORE DELIVERED + real-tested**; the app-target swap is a one-file change once Xcode compiles the same contract.
- **C (15)** offline PDF — the C02 layout/render split exists (pure-geometry + the UIKit call); promoting the layout math into WorkCamCore for toolchain tests is the next slice.
- **D (10)** ZIP — ZipWriter 7/7 + independent-reader twins carried; **ZIP64 EOCD64 honestly NOT_STARTED** (STORED classic-boundary shipped; the two are different capabilities and are never conflated — G08).
- **E (15)** capture/trust — carried (identity ledger, backpressure, honest states); hardware legs unchanged.
- **F (15)** sync — transport + boot wire from RC1; the SQLite outbox integration now rides the real-tested LocalSQL surface.
- **G/H/I/J/K/L** — the remaining product slices per the sheet.
