set -euo pipefail
cd "$WORK"
run check | tee check.txt
run render --json > render.json
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy -an "$OUT/cut.mp4"   # the site copy has no sound track
cp check.txt "$OUT/check.txt"
ffmpeg -hide_banner -loglevel error -y -ss 9 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
still() { # name time
  run still --at "$2" --json > s.json
  cp "$(jq -r .output s.json)" "$OUT/$1.png"
}
still plain 1s
still blur 3s
still sharpen 5s
still pull-start 6.1s
still pull-end 7.9s
still around 9s
# verify reports the sharpness check for the project above.
run verify --json out.mp4 > verify.json
jq -r '.checks[] | select(.name == "sharpness") | "\(.status)  \(.name): \(.message)"' verify.json > "$OUT/sharpness.txt"
# Same project with a blur and a sharpen too weak to see: radius 0.1 and amount 0.1.
sed -e 's/blur: {radius: 8}/blur: {radius: 0.1}/' -e 's/amount: 3, size: 7/amount: 0.1, size: 3/' \
    -e 's/file: out.mp4/file: weak.mp4/' edit.dalcy.yaml > weak.dalcy.yaml
run render -p weak.dalcy.yaml --json > render-weak.json
run verify -p weak.dalcy.yaml --json weak.mp4 > verify-weak.json
jq -r '.checks[] | select(.name == "sharpness") | "\(.status)  \(.name): \(.message)"' verify-weak.json > "$OUT/sharpness-weak.txt"
# Values past the limits: a radius of 300, a blur whose radius is 0, an even sharpen size and an amount of 9.
sed -e 's/blur: {radius: 8}/blur: {radius: 300}/' \
    -e 's/amount: 3, size: 7/amount: 9, size: 8/' \
    -e 's/radius: \[{at: 0s, value: 0}, {at: 2s, value: 16, ease: in_out}\]/radius: [{at: 0s, value: 0}, {at: 2s, value: 0}]/' \
    edit.dalcy.yaml > bad.dalcy.yaml
# The page says exit code 1 here; any other status stops the build.
status=0
run check -p bad.dalcy.yaml > bad-check.txt 2>&1 || status=$?
[ "$status" -eq 1 ] || { echo "check of bad.dalcy.yaml exited $status, want 1" >&2; exit 1; }
cp bad-check.txt "$OUT/bad-check.txt"
# The even size on its own: the amount is valid (3), so check reaches the size. Exit code 1 again.
sed -e 's/amount: 3, size: 7/amount: 3, size: 8/' edit.dalcy.yaml > bad-size.dalcy.yaml
status=0
run check -p bad-size.dalcy.yaml > bad-size-check.txt 2>&1 || status=$?
[ "$status" -eq 1 ] || { echo "check of bad-size.dalcy.yaml exited $status, want 1" >&2; exit 1; }
cp bad-size-check.txt "$OUT/bad-size-check.txt"
