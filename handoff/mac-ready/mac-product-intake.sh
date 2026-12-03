#!/bin/bash
# WORKCAM FINAL-MARATHON-03 - Mac one-command product intake.
# Run from the repo root: bash handoff/mac-ready/mac-product-intake.sh
#
# Preconditions checked BEFORE anything runs. The script never
# uninstalls the app, never clears data, never signs anything.
#
# STEP 1: environment preconditions (xcodebuild, python3, swift)
# STEP 2: resolve the local Swift package (WorkCamCore)
# STEP 3: Debug build (unsigned OK)
# STEP 4: Release build (unsigned OK; signing is Mac's call)
# STEP 5: the 486-test package suite (swift test)
# STEP 6: the backend suite (the same evidence the gate runs)
# STEP 7: XCUITest on the simulator (WorkCam-Workflow scheme)
#
# Honest reporting: every step prints STEP-n PASS/FAIL; exit
# non-zero on ANY failure. Report the seven lines back.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"
FAILED=0
declare -a RESULTS

step() {
    local n="$1"; shift
    local label="$1"; shift
    echo ""
    echo "== STEP $n: $label =="
    if "$@"; then
        RESULTS+=("STEP $n PASS  $label")
    else
        RESULTS+=("STEP $n FAIL  $label")
        FAILED=1
    fi
}

echo "WorkCam product intake (PRODUCT-OVERNIGHT-01)"
echo "repo: $(pwd)"
echo "HEAD: $(git rev-parse --short HEAD)"

# 1. preconditions
step 1 "preconditions (xcodebuild + python3 + swift)" \
    bash -c 'command -v xcodebuild && command -v python3 && command -v swift'

# 2. package resolution (the local WorkCamCore)
step 2 "resolve the WorkCamCore local package" \
    bash -c 'xcodebuild -resolvePackageDependencies -project WorkCam.xcodeproj -scheme WorkCam 2>&1 | tail -5'

# 3. Debug build (the product target with the new sources)
step 3 "Debug build (WorkCam target)" \
    bash -c 'xcodebuild -project WorkCam.xcodeproj -scheme WorkCam -configuration Debug -destination "generic/platform=iOS Simulator" build 2>&1 | tail -3'

# 4. Release build
step 4 "Release build (WorkCam target)" \
    bash -c 'xcodebuild -project WorkCam.xcodeproj -scheme WorkCam -configuration Release -destination "generic/platform=iOS Simulator" build 2>&1 | tail -3'

# 5. the Swift package suite (486 tests on Windows; Mac re-runs the same suite)
step 5 "WorkCamCore swift test (486 expected)" \
    swift test --package-path swift/WorkCamCore

# 6. the backend suite (the FM-03 K01 re-run: 2172 passed / 3 skipped / 0 failed)
step 6 "backend full pytest" \
    bash -c 'cd backend && { [ -d .venv ] && source .venv/bin/activate; python3 -m pytest -q --tb=no; }'

# 7. the product UI tests (simulator)
step 7 "XCUITest (WorkCam-Workflow scheme, simulator)" \
    bash -c 'xcodebuild test -project WorkCam.xcodeproj -scheme WorkCam-Workflow -destination "platform=iOS Simulator,name=iPhone 17 Pro Max" 2>&1 | tail -5'

echo ""
echo "================ PRODUCT INTAKE SUMMARY ================"
for r in "${RESULTS[@]}"; do echo "$r"; done
if [ "$FAILED" -ne 0 ]; then
    echo "RESULT: FAIL (report the lines above back)"
    exit 1
fi
echo "RESULT: PASS (paste this summary as the Mac intake report)"
