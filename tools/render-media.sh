#!/bin/bash
# Make the media of one page: tools/render-media.sh <page>
# Runs media-src/<page>/make.sh under CPU and memory limits, with these variables set:
#   DALCY  the dalcy binary          WORK  a scratch project directory for the page
#   OUT    media/<page>/             SRC   directory of source footage (not committed)
# Environment: DALCY (default .tmp/bin/dalcy), SRC (default .tmp/src/tos/media), DALCY_COMMIT (the dalcy
# commit the binary was built from, recorded in PROVENANCE.txt).
set -eu
page=${1:?usage: render-media.sh <page>}
root=$(cd "$(dirname "$0")/.." && pwd)
export DALCY=${DALCY:-$root/.tmp/bin/dalcy}
export SRC=${SRC:-$root/.tmp/src/tos/media}
export WORK=$root/.tmp/work/$page
export OUT=${OUT_DIR:-$root/media/$page}   # OUT_DIR: write somewhere else, to compare without touching media/
rm -rf "$WORK"; mkdir -p "$WORK" "$OUT"
cp "$root/media-src/$page/"* "$WORK/"
ln -s "$SRC" "$WORK/media"
{
  echo "page: $page"
  echo "dalcy: ${DALCY_COMMIT:-unknown}"
  echo "ffmpeg: $(ffmpeg -version | head -1)"
  echo "made: $(date -u +%Y-%m-%d)"
} > "$OUT/PROVENANCE.txt"
# run: make.sh calls "run <dalcy args>". It writes the command to $OUT/commands.txt, which the pages show, and runs it.
: > "$OUT/commands.txt"
run() { echo "dalcy $*" >> "$OUT/commands.txt"; "$DALCY" "$@"; }
export -f run
systemd-run --user --scope -q -p CPUQuota=200% -p MemoryMax=2G -p MemorySwapMax=0 \
  nice -n 10 bash "$WORK/make.sh"
