#!/bin/bash
# Owner: noize-qa. Exports 30-second audition WAVs of every catalog sound (docs/04-DSP-NEN-TANG.md, docs/08-KIEM-THU.md mục 4).
# Default parameters, seed fnv1a64(id), 48 kHz, multiplied by the gainDb of the catalog. Writes <out>/<id>.wav and <out>/index.md.
#
# Usage: scripts/export-auditions.sh [--calibrated]
#   --calibrated             take gainDb from build/calibration/catalog.calibrated.json (run calibrate-loudness.sh first)
#   NOIZE_CATALOG_PATH=<f>   take gainDb from another catalog.json
#   NOIZE_OUTPUT_DIR=<dir>   output directory (default: <repo>/build/auditions)
#   NOIZE_SCRATCH=<name>     SwiftPM scratch name under .build/ (default: noize-qa-release)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${NOIZE_OUTPUT_DIR:-$ROOT/build/auditions}"
SCRATCH="${NOIZE_SCRATCH:-noize-qa-release}"
if [[ "${1:-}" == "--calibrated" ]]; then
  CAL="$ROOT/build/calibration/catalog.calibrated.json"
  [[ -f "$CAL" ]] || { echo "Missing $CAL: run scripts/calibrate-loudness.sh first" >&2; exit 1; }
  export NOIZE_CATALOG_PATH="$CAL"
fi
mkdir -p "$OUT"
export NOIZE_AUDITION=1
export NOIZE_OUTPUT_DIR="$OUT"
"$ROOT/tools/swift-test.sh" "$SCRATCH" -c release --filter NoizeToolsTests.AuditionExport
echo
echo "Auditions: $OUT  (index: $OUT/index.md)"
