#!/bin/bash
# Owner: noize-qa. Loudness calibration of every catalog sound (docs/04-DSP-NEN-TANG.md, docs/08-KIEM-THU.md mục 4).
# Renders each sound at default parameters (30 s; 180 s for thunder, bell, drips, owl), measures K-weighted loudness
# (ITU-R BS.1770-4) and proposes gainDb so that every sound sits at -20 dB (tonal sounds -26 dB).
# Writes <out>/report.md, <out>/report.csv and <out>/catalog.calibrated.json. It NEVER touches catalog.json: the lead applies it.
#
# Usage: scripts/calibrate-loudness.sh
#   NOIZE_OUTPUT_DIR=<dir>   output directory (default: <repo>/build/calibration)
#   NOIZE_SCRATCH=<name>     SwiftPM scratch name under .build/ (default: noize-qa-release)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${NOIZE_OUTPUT_DIR:-$ROOT/build/calibration}"
SCRATCH="${NOIZE_SCRATCH:-noize-qa-release}"
mkdir -p "$OUT"
export NOIZE_CALIBRATE=1
export NOIZE_OUTPUT_DIR="$OUT"
"$ROOT/tools/swift-test.sh" "$SCRATCH" -c release --filter NoizeToolsTests.CalibrationReport
echo
echo "Report:    $OUT/report.md"
echo "CSV:       $OUT/report.csv"
echo "Catalog:   $OUT/catalog.calibrated.json  (compare: git diff --no-index Packages/NoizeKit/Sources/NoizeCore/Resources/catalog.json \"$OUT/catalog.calibrated.json\")"
