#!/bin/bash
# Owner: noize-sound-recorded. Renders every recorded sound through the real recording engine and measures docs/10-BAN-THU.md §6:
# level, peak, what the −1 dBFS ceiling costs, adjustable params, seams, 10-minute repeat. Numbers only; no audio files are written.
# Writes <out>/level.md, adjust.md, seams.md, repeat.md.
#
# Usage: scripts/audit-recordings.sh
#   NOIZE_OUTPUT_DIR=<dir>          output directory (default: <repo>/build/recording-audit)
#   NOIZE_SCRATCH=<name>            SwiftPM scratch name under .build/ (default: noize-sound-recorded-release)
#   NOIZE_AUDIT_ONLY=a,b            only these sound ids
#   NOIZE_AUDIT_STAGES=level,adjust,seams,repeat   stages to run (default: all; repeat is the slowest)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${NOIZE_OUTPUT_DIR:-$ROOT/build/recording-audit}"
SCRATCH="${NOIZE_SCRATCH:-noize-sound-recorded-release}"
mkdir -p "$OUT"
export NOIZE_AUDIT_RECORDINGS=1
export NOIZE_OUTPUT_DIR="$OUT"
"$ROOT/tools/swift-test.sh" "$SCRATCH" -c release --filter NoizeToolsTests.RecordingEngineAudit
echo
echo "Reports: $OUT/{level,adjust,seams,repeat}.md"
