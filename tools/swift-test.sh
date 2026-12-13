#!/bin/bash
# Owner: lead. Runs `swift test` on NoizeKit with a per-agent scratch path.
# Usage: tools/swift-test.sh <agent> [swift test args...]
#   tools/swift-test.sh noize-dsp --filter NoizeDSPTests
#   tools/swift-test.sh noize-dsp-release -c release --filter Benchmark
# Tests use Swift Testing (import Testing). On Command Line Tools without Xcode the
# TestingMacros plugin is sometimes not found on incremental builds; loading it
# explicitly makes runs stable. With full Xcode selected the flag is not added.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AGENT="${1:?usage: tools/swift-test.sh <agent> [swift test args...]}"
shift
SWIFT_BIN="$(xcrun --find swift 2>/dev/null || command -v swift)"
TOOLCHAIN_USR="$(cd "$(dirname "$SWIFT_BIN")/.." && pwd)"
PLUGIN="$TOOLCHAIN_USR/lib/swift/host/plugins/testing/libTestingMacros.dylib"
EXTRA=()
if [[ "$TOOLCHAIN_USR" == *CommandLineTools* && -f "$PLUGIN" ]]; then
  EXTRA=(-Xswiftc -load-plugin-library -Xswiftc "$PLUGIN")
fi
exec swift test --package-path "$ROOT/Packages/NoizeKit" --scratch-path "$ROOT/.build/$AGENT" ${EXTRA[@]+"${EXTRA[@]}"} "$@"
