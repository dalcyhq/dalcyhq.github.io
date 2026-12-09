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
still() { # project name time
  run still --at "$3" -p "$1.dalcy.yaml" --json > "still-$2.json"
  nonempty "still-$2.json"
  cp "$(jq -er .output "still-$2.json")" "$OUT/$2.png"
  nonempty "$OUT/$2.png"
}
for p in grow hole; do
  run check -p $p.dalcy.yaml > check-$p.txt
  nonempty check-$p.txt
  run render -p $p.dalcy.yaml --json > render-$p.json
  nonempty render-$p.json
done
cp check-grow.txt "$OUT/check.txt"
ffmpeg -hide_banner -loglevel error -y -i grow.mp4 -c copy -an "$OUT/cut.mp4"   # the site copy has no sound track
nonempty "$OUT/cut.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 1 -i grow.mp4 -frames:v 1 -q:v 4 "$OUT/poster.jpg"
nonempty "$OUT/poster.jpg"
still grow start 0.1s
still grow middle 1s
still grow end 2.9s
still hole hole 1s
# verify: the window_motion line, and the exit status of verify, which must be 0.
run verify -p grow.dalcy.yaml --json grow.mp4 > verify-grow.json
nonempty verify-grow.json
jq -er '.checks[] | select(.name == "window_motion") | "\(.status)  \(.name): \(.message)"' verify-grow.json > "$OUT/window-motion.txt"
nonempty "$OUT/window-motion.txt"
# Two refusals. Each variant changes the one thing the page names.
# 1. the clip is on the first video track: grow.dalcy.yaml without its lower track
sed -e 's|file: grow.mp4|file: first.mp4|' -e '/^  - name: main/,/audio: false}$/d' -e 's|name: over|name: main|' grow.dalcy.yaml > first.dalcy.yaml
cmp -s grow.dalcy.yaml first.dalcy.yaml && { echo "first.dalcy.yaml equals grow.dalcy.yaml" >&2; exit 1; }
expect 1 first-check.txt "on the first video track" run check -p first.dalcy.yaml
cp first-check.txt "$OUT/first-check.txt"
# 2. the clip also has a key: grow.dalcy.yaml with one more effect line before its shape_mask
sed -e 's|file: grow.mp4|file: withkey.mp4|' -e 's|^          - shape_mask:|          - luma_key: {luma: 1}\n          - shape_mask:|' grow.dalcy.yaml > withkey.dalcy.yaml
cmp -s grow.dalcy.yaml withkey.dalcy.yaml && { echo "withkey.dalcy.yaml equals grow.dalcy.yaml" >&2; exit 1; }
expect 1 withkey-check.txt "has a key and a shape_mask" run check -p withkey.dalcy.yaml
cp withkey-check.txt "$OUT/withkey-check.txt"
# The export keeps the effect in metadata.dalcy; the warning goes to stderr, so both streams are kept.
run export otio -p grow.dalcy.yaml > export.txt 2>&1
nonempty export.txt
grep -qF "shape_mask kept in metadata.dalcy, not as OTIO effects" export.txt || { echo "export.txt lacks the shape_mask warning" >&2; exit 1; }
sed -n 1p export.txt > "$OUT/export-warning.txt"
nonempty "$OUT/export-warning.txt"
