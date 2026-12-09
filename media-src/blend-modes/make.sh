set -euo pipefail
cd "$WORK"
# The upper picture is made here, not taken from a film: orange at the left, blue at the right, fully opaque.
ffmpeg -hide_banner -loglevel error -y -f lavfi \
  -i "color=c=black:s=960x400:d=1,format=rgba,geq=r='255+(45-255)*X/W':g='138+(91-138)*X/W':b='61+(255-61)*X/W':a=255" \
  -frames:v 1 wash.png
cp wash.png "$OUT/wash.png"
run check | tee check.txt
cp check.txt "$OUT/check.txt"
run render --json > render.json
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy -an "$OUT/cut.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 5 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
still() { # name time
  run still --at "$2" --json > s.json
  cp "$(jq -r .output s.json)" "$OUT/$1.png"
}
still plain 1s
still multiply 3s
still screen 5s
still overlay 7s
still difference 9s
still half 11s
run verify --json out.mp4 > verify.json
jq -r '.checks[] | select(.name == "blend") | "\(.status)  \(.name): \(.message)"' verify.json > "$OUT/blend.txt"
# A copy where the half-opacity wash has an opacity of 0.001: under 5% opaque, so the check cannot measure it.
sed -e 's/opacity: 0.5/opacity: 0.001/' -e 's/file: out.mp4/file: weak.mp4/' \
    edit.dalcy.yaml > weak.dalcy.yaml
run render -p weak.dalcy.yaml --json > render-weak.json
run verify -p weak.dalcy.yaml --json weak.mp4 > verify-weak.json
jq -r '.checks[] | select(.name == "blend") | "\(.status)  \(.name): \(.message)"' verify-weak.json > "$OUT/blend-weak.txt"
# Refusals: an unknown mode and a mode other than normal on the first track. An explicit normal on the first track passes.
sed -e '0,/blend: multiply/s//blend: colorize/' edit.dalcy.yaml > bad-mode.dalcy.yaml
awk 'BEGIN{n=0} /^  - name: main/ {print; getline; print; print "    blend: screen"; next} {print}' \
    edit.dalcy.yaml > bad-first.dalcy.yaml
status=0
run check -p bad-mode.dalcy.yaml > bad-mode-check.txt 2>&1 || status=$?
[ "$status" -eq 1 ] || { echo "check of bad-mode.dalcy.yaml exited $status, want 1" >&2; exit 1; }
cp bad-mode-check.txt "$OUT/bad-mode-check.txt"
sed -e '0,/    blend: screen/s//    blend: normal/' bad-first.dalcy.yaml > normal-first.dalcy.yaml
run check -p normal-first.dalcy.yaml > normal-first-check.txt
cp normal-first-check.txt "$OUT/normal-first-check.txt"
status=0
run check -p bad-first.dalcy.yaml > bad-first-check.txt 2>&1 || status=$?
[ "$status" -eq 1 ] || { echo "check of bad-first.dalcy.yaml exited $status, want 1" >&2; exit 1; }
cp bad-first-check.txt "$OUT/bad-first-check.txt"
# The OTIO export keeps the mode in metadata.dalcy of the track and warns on stderr; only the warnings are kept.
status=0
run export otio -o out.otio > /dev/null 2> export.txt || status=$?
[ "$status" -eq 0 ] || { echo "export exited $status, want 0" >&2; exit 1; }
cp export.txt "$OUT/export.txt"
