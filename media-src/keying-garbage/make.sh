set -euo pipefail
cd "$WORK"
# Every dalcy run below stops the build on a nonzero exit status, and every text file a page quotes is checked to be
# non-empty before it is copied. A run that is meant to fail goes through expect, which wants one exact status and
# a phrase of the diagnostic, so another error cannot stand in for the one the page names.
nonempty() { [ -s "$1" ] || { echo "$1 is empty" >&2; exit 1; }; }
expect() { # status file phrase command...
  local want=$1 file=$2 phrase=$3; shift 3
  local status=0
  "$@" > "$file" 2>&1 || status=$?
  [ "$status" -eq "$want" ] || { echo "$* exited $status, want $want" >&2; exit 1; }
  nonempty "$file"
  grep -qF -- "$phrase" "$file" || { echo "$file lacks: $phrase" >&2; exit 1; }
}
for p in plain garbage invert; do
  run check -p $p.dalcy.yaml > check-$p.txt
  nonempty check-$p.txt
  run render -p $p.dalcy.yaml --json > render-$p.json
  nonempty render-$p.json
done
run still --at 1s -p invert.dalcy.yaml --json > still-invert.json
nonempty still-invert.json
cp "$(jq -er .output still-invert.json)" "$OUT/invert-1s.png"
nonempty "$OUT/invert-1s.png"
cp check-garbage.txt "$OUT/check.txt"
# The comparison clip: the key alone on the left, the key with its garbage matte on the right. No sound.
ffmpeg -hide_banner -loglevel error -y -i plain.mp4 -i garbage.mp4 -filter_complex "[0:v][1:v]hstack" \
  -c:v libx264 -crf 28 -preset slow -an -movflags +faststart "$OUT/compare.mp4"
nonempty "$OUT/compare.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 1 -i "$OUT/compare.mp4" -frames:v 1 -q:v 4 "$OUT/poster.jpg"
nonempty "$OUT/poster.jpg"
# Two refusals. Each variant of garbage.dalcy.yaml changes the one thing the page names.
# 1. the window runs out of the 640x360 picture: x is 400 and 400 + 280 is more than 640
sed -e 's|x: 40, y: 30, w: 280, h: 330|x: 400, y: 30, w: 280, h: 330|' garbage.dalcy.yaml > outside.dalcy.yaml
cmp -s garbage.dalcy.yaml outside.dalcy.yaml && { echo "outside.dalcy.yaml equals garbage.dalcy.yaml" >&2; exit 1; }
expect 1 outside-check.txt "must be a part of the 640x360 picture" run check -p outside.dalcy.yaml
cp outside-check.txt "$OUT/outside-check.txt"
# 2. garbage with no fields
sed -e 's|garbage: {shape: rect, x: 40, y: 30, w: 280, h: 330}|garbage: {}|' garbage.dalcy.yaml > empty.dalcy.yaml
cmp -s garbage.dalcy.yaml empty.dalcy.yaml && { echo "empty.dalcy.yaml equals garbage.dalcy.yaml" >&2; exit 1; }
expect 1 empty-check.txt "garbage takes the fields of a window and invert" run check -p empty.dalcy.yaml
cp empty-check.txt "$OUT/empty-check.txt"
