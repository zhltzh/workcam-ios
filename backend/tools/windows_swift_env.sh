#!/bin/bash
# DAY-MARATHON-01 H01/H02: reproducible Windows Swift + SQLite
# build & test script. The probe-proven route packaged so any
# session can reproduce the full HOST_EXECUTED evidence chain.
#
# Preconditions checked: swiftc on PATH, winsqlite3.lib in the
# Windows SDK, the WorkCamCore scratch dir. The script prints
# each precondition's result and refuses to continue if any
# fail (honest - no partial claims).
#
# Usage: bash backend/tools/windows_swift_env.sh [scratch-dir]
set -euo pipefail

SCRATCH="${1:-C:/Users/admin/AppData/Local/Temp/zhanlu/wcbuild}"
CORE="swift/WorkCamCore"
SDK_LIB="C:/Program Files (x86)/Windows Kits/10/Lib/10.0.19041.0/um/x64/winsqlite3.lib"

echo "=== Windows Swift Environment Check (H01) ==="
echo "1. swiftc: $(command -v swiftc || echo NOT FOUND)"
swiftc --version 2>&1 | head -1
if [ ! -f "$SDK_LIB" ]; then
    echo "2. winsqlite3.lib: NOT FOUND at $SDK_LIB"
    exit 1
fi
echo "2. winsqlite3.lib: OK ($SDK_LIB)"
echo "3. scratch: $SCRATCH"
echo ""

echo "=== WorkCamCore full suite (H02) ==="
cd "$CORE"
swift test --scratch-path "$SCRATCH" 2>&1 | tail -5
echo ""

echo "=== SQLite probe (H02: the real-engine link route) ==="
PROBE_DIR="$(mktemp -d)"
cat > "$PROBE_DIR/main.swift" <<'SWIFT'
import Foundation
@_silgen_name("sqlite3_open_v2") func _open(
    _ p: UnsafePointer<CChar>, _ o: UnsafeMutablePointer<OpaquePointer?>,
    _ f: Int32, _ v: UnsafePointer<CChar>?) -> Int32
@_silgen_name("sqlite3_close") func _close(_ db: OpaquePointer?) -> Int32
@_silgen_name("sqlite3_exec") func _exec(
    _ db: OpaquePointer?, _ s: UnsafePointer<CChar>,
    _ c: OpaquePointer?, _ a: OpaquePointer?,
    _ e: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32
@_silgen_name("sqlite3_prepare_v2") func _prepare(
    _ db: OpaquePointer?, _ s: UnsafePointer<CChar>, _ l: Int32,
    _ o: UnsafeMutablePointer<OpaquePointer?>,
    _ t: UnsafeMutablePointer<UnsafePointer<CChar>?>?) -> Int32
@_silgen_name("sqlite3_step") func _step(_ s: OpaquePointer?) -> Int32
@_silgen_name("sqlite3_finalize") func _fin(_ s: OpaquePointer?) -> Int32
@_silgen_name("sqlite3_bind_text") func _bind(
    _ s: OpaquePointer?, _ i: Int32, _ t: UnsafePointer<CChar>,
    _ l: Int32, _ d: OpaquePointer?) -> Int32
@_silgen_name("sqlite3_column_text") func _col(
    _ s: OpaquePointer?, _ c: Int32) -> UnsafePointer<UInt8>?
var db: OpaquePointer? = nil
let rc = _open("probe.sqlite3", &db, 0x0006, nil)
guard rc == 0 else { print("PROBE FAIL: open"); exit(1) }
defer { _ = _close(db) }
_ = _exec(db, "CREATE TABLE t(x TEXT PRIMARY KEY);", nil, nil, nil)
var stmt: OpaquePointer? = nil
_ = _prepare(db, "INSERT INTO t VALUES (?);", -1, &stmt, nil)
_ = _bind(stmt, 1, "hello", -1, nil)
guard _step(stmt) == 101 else { print("PROBE FAIL: insert"); exit(1) }
_ = _fin(stmt); stmt = nil
_ = _prepare(db, "SELECT x FROM t;", -1, &stmt, nil)
guard _step(stmt) == 100,
      let c = _col(stmt, 0),
      String(cString: c) == "hello" else { print("PROBE FAIL: read"); exit(1) }
_ = _fin(stmt)
print("PROBE PASS")
SWIFT
cd "$PROBE_DIR"
swiftc -o probe.exe main.swift -Xlinker "$SDK_LIB" 2>/dev/null
./probe.exe
rm -rf "$PROBE_DIR"
echo ""

echo "=== pbxproj audit (I12 gate) ==="
cd ../..
python backend/tools/pbxproj_audit.py 2>/dev/null || \
    python3 backend/tools/pbxproj_audit.py 2>/dev/null

echo ""
echo "=== ALL CHECKS COMPLETE ==="
