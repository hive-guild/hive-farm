#!/bin/sh
# Offline UI preview for HIVE Farm: ./tools/preview/run.sh [outdir] [scenarioFilter]
set -eu
command -v python3 >/dev/null 2>&1 || { echo "python3 not found" >&2; exit 2; }
command -v lua5.1 >/dev/null 2>&1 || { echo "lua5.1 not found" >&2; exit 2; }
ROOT=$(python3 -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$(dirname "$0")/../..")
OUT=$(python3 -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "${1:-/tmp/hivefarm-preview}")
FILTER=${2:-}
case "$OUT" in
    "$ROOT"|"$ROOT"/*) echo "outdir must be outside the repo: $OUT" >&2; exit 2 ;;
esac
WORK="$OUT/.work"
rm -rf "$WORK"
mkdir -p "$WORK/json" "$OUT"
rm -f "$OUT"/hud-*.png "$OUT"/window-*.png "$OUT"/toast-*.png "$OUT"/tour-*.png "$OUT"/merchant-*.png "$OUT"/minimap-*.png "$OUT"/loot-*.png
cd "$ROOT"
python3 -I tools/preview/render.py metrics "$WORK/metrics.lua"
lua5.1 tools/preview/capture.lua "$ROOT" "$WORK/metrics.lua" "$WORK/json" ${FILTER:+"$FILTER"} >/dev/null
python3 -I tools/preview/render.py render "$WORK/json" "$OUT"
