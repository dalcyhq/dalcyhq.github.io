set -eu
# Media of ui.html. Needs, beside the variables tools/render-media.sh sets:
#   SHOTS     the PNG screenshots taken of dalcy-ui with headless Chromium (names in SHOT_NAMES below)
#   DALCY_UI  the dalcy-ui binary the screenshots were taken from
#   UI_COMMIT the dalcy-ui commit it was built from
: "${SHOTS:?set SHOTS}" "${DALCY_UI:?set DALCY_UI}" "${UI_COMMIT:?set UI_COMMIT}"
cd "$WORK"
fail() { echo "make.sh: $*" >&2; exit 1; }

# New edit runs `dalcy init --json .` in the opened folder (internal/media/project.go). Run the same command here on
# the same three files.
mkdir trip
cp media/celia.mp4 media/ship.mp4 media/thom.mp4 trip/
cd trip
run init --json . > "$OUT/init.json"
[ "$(jq -r .project "$OUT/init.json")" = edit.dalcy.yaml ] || fail "init: project is not edit.dalcy.yaml"
[ "$(jq -r '.clips | length' "$OUT/init.json")" = 3 ] || fail "init: want 3 clips"
[ "$(jq -r '[.clips[].media] | join(",")' "$OUT/init.json")" = celia,ship,thom ] || fail "init: clip media"
[ "$(jq -r '[.clips[].id] | join(",")' "$OUT/init.json")" = clip-1,clip-2,clip-3 ] || fail "init: clip ids"
[ "$(jq -r '[.clips[].frames] | join(",")' "$OUT/init.json")" = 98,99,144 ] || fail "init: clip frames"
[ "$(jq -r .frames "$OUT/init.json")" = 341 ] || fail "init: total frames"
cp edit.dalcy.yaml "$OUT/init-project.yaml"
# A second init is refused: the project exists.
status=0
run init . > ../init-again.out 2>&1 || status=$?
[ "$status" -eq 1 ] || fail "second init exited $status, want 1"
want='dalcy: edit.dalcy.yaml exists; use --force to replace it and renumber its clips'
[ "$(cat ../init-again.out)" = "$want" ] || fail "second init printed something else"
cp ../init-again.out "$OUT/init-again.txt"
cd ..

# The start-up check: dalcy-ui with no dalcy on PATH names it and exits 1.
ffdir=$(dirname "$(command -v ffmpeg)")
status=0
env PATH="/usr/bin:$ffdir" "$DALCY_UI" --no-open trip > startup.out 2>&1 || status=$?
[ "$status" -eq 1 ] || fail "dalcy-ui without dalcy exited $status, want 1"
grep -qx 'dalcy-ui: missing: dalcy is not on PATH; install it with: go install github.com/dalcyhq/dalcy/cmd/dalcy@latest' \
  startup.out || fail "start-up check: no missing-dalcy line"
grep -qx 'dalcy-ui: cannot start until the programs above are installed' startup.out || fail "start-up check: no last line"
[ "$(wc -l < startup.out)" -eq 2 ] || fail "start-up check: want 2 lines"
{ echo "\$ dalcy-ui --no-open trip"; cat startup.out; echo "exit $status"; } > "$OUT/startup.txt"

# Screenshots: quantize each PNG to a 256-colour palette, then check its size and bytes.
SHOT_NAMES="new-edit-before new-edit-after media-cards timeline chips viewer-source viewer-draft viewer-still scopes
scope-check jobs"
# media-cards is the file list of the media page, cut from the full-page shot.
ffmpeg -hide_banner -loglevel error -y -i "$SHOTS/media-page.png" -vf crop=1265:470:0:1160 media-cards.png
# scope-check keeps the scopes only, from the scope line to the end of dalcy's vectorscope; the viewer picture above
# them is the same frame as viewer-draft.
ffmpeg -hide_banner -loglevel error -y -i "$SHOTS/scope-check.png" -vf crop=1217:700:0:408 scope-check.png
: > "$OUT/shots.txt"
for name in $SHOT_NAMES; do
  src="$SHOTS/$name.png"
  [ -s "$name.png" ] && src=$name.png
  [ -s "$src" ] || fail "missing screenshot $src"
  ffmpeg -hide_banner -loglevel error -y -i "$src" \
    -vf "split[a][b];[a]palettegen=max_colors=256:stats_mode=full[p];[b][p]paletteuse=dither=none" \
    "$OUT/$name.png"
  size=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0:s=x "$OUT/$name.png")
  [[ "$size" =~ ^[0-9]+x[0-9]+$ ]] || fail "$name: ffprobe size '$size'"
  bytes=$(stat -c %s "$OUT/$name.png")
  [ "$bytes" -le 204800 ] || fail "$name: $bytes bytes, over 200 KB"
  echo "$name.png $size $bytes" >> "$OUT/shots.txt"
done
[ "$(wc -l < "$OUT/shots.txt")" -eq 11 ] || fail "want 11 screenshots"
echo "dalcy-ui $UI_COMMIT" > "$OUT/ui-commit.txt"
