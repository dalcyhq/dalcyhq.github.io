#!/bin/bash
# Make the media of one page: tools/render-media.sh <page>
# Runs media-src/<page>/make.sh under CPU and memory limits, with these variables set:
#   DALCY  the dalcy binary          WORK  a scratch project directory for the page
#   OUT    media/<page>/             SRC   directory of source footage (not committed)
# Environment: DALCY (default .tmp/bin/dalcy), SRC (default .tmp/src/tos/media).
set -eu
page=${1:?usage: render-media.sh <page>}
# The page name selects a media source directory, so it must be one plain name.
case "$page" in */* | . | .. | -*) echo "render-media.sh: bad page name '$page'" >&2; exit 2 ;; esac
root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"
export DALCY=${DALCY:-$root/.tmp/bin/dalcy}
export SRC=${SRC:-$root/.tmp/src/tos/media}
export OUT=${OUT_DIR:-$root/media/$page}   # OUT_DIR: write somewhere else, to compare without touching media/
WORK=$(mktemp -d "$root/.render.XXXXXX")
export WORK
trap 'cd "$root" && rm -rf -- "${WORK:?}"' EXIT
mkdir -p "$OUT"
cp "$root/media-src/$page/"* "$WORK/"
ln -s "$SRC" "$WORK/media"
# run: make.sh calls "run <dalcy args>". It writes the command to $OUT/commands.txt, which the pages show, and runs it.
: > "$OUT/commands.txt"
# exits.txt holds "<exit status> <command>" for each run; review compares it with what a page says about the exit.
: > "$OUT/exits.txt"
run() { echo "dalcy $*" >> "$OUT/commands.txt"; local rc=0; "$DALCY" "$@" || rc=$?; echo "$rc dalcy $*" >> "$OUT/exits.txt"; return $rc; }
export -f run
systemd-run --user --scope -q -p CPUQuota=200% -p MemoryMax=2G -p MemorySwapMax=0 \
  nice -n 10 bash "$WORK/make.sh"
