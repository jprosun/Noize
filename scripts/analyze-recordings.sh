#!/bin/bash
# Owner: noize-sound-recorded. Measures the 30 bundled recordings for recordings.json (docs/10-BAN-THU.md §2, §4):
# gainDb, trim, exclude, cuts (cycles and drips), rootHz. It NEVER touches recordings.json: compare and merge by hand.
# Writes <out>/report.md, <out>/analysis.json and <out>/recordings.measured.json (the `recordings` object).
#
# Usage: scripts/analyze-recordings.sh
#   NOIZE_OUTPUT_DIR=<dir>      output directory (default: <repo>/build/recording-analysis)
#   NOIZE_SCRATCH=<name>        SwiftPM scratch name under .build/ (default: noize-sound-recorded-release)
#   NOIZE_ANALYZE_ONLY=a,b      only these recording ids (default: all)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${NOIZE_OUTPUT_DIR:-$ROOT/build/recording-analysis}"
SCRATCH="${NOIZE_SCRATCH:-noize-sound-recorded-release}"
mkdir -p "$OUT"
export NOIZE_ANALYZE_RECORDINGS=1
export NOIZE_OUTPUT_DIR="$OUT"
"$ROOT/tools/swift-test.sh" "$SCRATCH" -c release --filter NoizeToolsTests.RecordingAnalysisReport
echo
echo "Report:     $OUT/report.md"
echo "Analysis:   $OUT/analysis.json"
echo "Recordings: $OUT/recordings.measured.json  (compare with the \`recordings\` object of Packages/NoizeKit/Sources/NoizeAudio/Resources/Recordings/recordings.json)"
