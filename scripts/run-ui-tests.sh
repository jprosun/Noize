#!/bin/bash
# Owner: noize-qa. Runs the XCUITest smoke suite (UITests/) on ONE simulator that already exists and is chosen by the caller.
# Usage: scripts/run-ui-tests.sh <simulator UDID> [extra xcodebuild args, e.g. -only-testing:NoizeUITests/NoizeUITests/testSmokeFlow]
#   FRESH_INSTALL=1   uninstall the app first (resets onboarding and data)
# Needs `xcodegen generate` to have been run (lead). Results: build/noize-qa-uitests.xcresult
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UDID="${1:?usage: scripts/run-ui-tests.sh <simulator UDID> [xcodebuild args]}"
shift
BUNDLE_ID="${NOIZE_BUNDLE_ID:-com.yourname.noize}"
cd "$ROOT"
if [[ "${FRESH_INSTALL:-0}" == "1" ]]; then
  xcrun simctl uninstall "$UDID" "$BUNDLE_ID" 2>/dev/null || true
fi
rm -rf build/noize-qa-uitests.xcresult
xcodebuild -project Noize.xcodeproj -scheme Noize \
  -destination "id=$UDID" -derivedDataPath build/noize-qa \
  -resultBundlePath build/noize-qa-uitests.xcresult \
  -only-testing:NoizeUITests "$@" test
