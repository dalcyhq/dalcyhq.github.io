set -euo pipefail
cd "$WORK"
run check | tee check.txt
run render --json > render.json
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy -an "$OUT/cut.mp4"   # the site copy has no sound track
cp check.txt "$OUT/check.txt"
ffmpeg -hide_banner -loglevel error -y -ss 3 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
still() { # name time
  run still --at "$2" --json > s.json
  cp "$(jq -r .output s.json)" "$OUT/$1.png"
}
still plain 1s
still balance 3s
still balance-keep 5s
still vignette 7s
# verify reports grade_effect for the project above, then for the same project with a vignette too weak to see.
run verify --json out.mp4 > verify.json
jq -r '.checks[] | select(.name == "grade_effect") | "\(.status)  \(.name): \(.message)"' verify.json > "$OUT/grade-effect.txt"
sed -e 's/strength: 0.8/strength: 0.05/' -e 's/file: out.mp4/file: weak.mp4/' edit.dalcy.yaml > weak.dalcy.yaml
run render -p weak.dalcy.yaml --json > render-weak.json
run verify -p weak.dalcy.yaml --json weak.mp4 > verify-weak.json
jq -r '.checks[] | select(.name == "grade_effect") | "\(.status)  \(.name): \(.message)"' verify-weak.json > "$OUT/grade-effect-weak.txt"
# Values past the limits: an offset of 2, a balance whose offsets are all 0, and a vignette strength under 0.05.
sed -e '/id: balance$/,/highlights/s/blue: 0.25, red: -0.1/blue: 2, red: -0.1/' \
    -e '/id: balance-keep/,/keep_lightness/{s/shadows: {blue: 0.25, red: -0.1}/shadows: {red: 0}/;s/highlights: {red: 0.2, blue: -0.15}/highlights: {blue: 0}/}' \
    -e 's/strength: 0.8/strength: 0.01/' edit.dalcy.yaml > bad.dalcy.yaml
# The page says exit code 1 here; any other status stops the build.
status=0
run check -p bad.dalcy.yaml > bad-check.txt 2>&1 || status=$?
[ "$status" -eq 1 ] || { echo "check of bad.dalcy.yaml exited $status, want 1" >&2; exit 1; }
cp bad-check.txt "$OUT/bad-check.txt"
