#!/bin/sh
# Offline UI preview for HIVE Farm: ./tools/preview/run.sh [outdir] [scenarioFilter]
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
OUT=${1:-/tmp/hivefarm-preview}
FILTER=${2:-}
case "$OUT" in
    "$ROOT"|"$ROOT"/*) echo "outdir must be outside the repo: $OUT" >&2; exit 2 ;;
esac
command -v lua5.1 >/dev/null 2>&1 || { echo "lua5.1 not found" >&2; exit 2; }
WORK="$OUT/.work"
rm -rf "$WORK"
mkdir -p "$WORK/json" "$OUT"
rm -f "$OUT"/hud-*.png "$OUT"/window-*.png "$OUT"/toast-*.png
cd "$ROOT"
python3 -I tools/preview/render.py metrics "$WORK/metrics.lua"
lua5.1 tools/preview/capture.lua "$ROOT" "$WORK/metrics.lua" "$WORK/json" $FILTER >/dev/null
python3 -I tools/preview/render.py render "$WORK/json" "$OUT"
