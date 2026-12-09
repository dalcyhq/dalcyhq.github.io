set -euo pipefail
cd "$WORK"
run check | tee check.txt
run render --json > render.json
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy -an "$OUT/cut.mp4"   # the site copy has no sound track
cp check.txt "$OUT/check.txt"
ffmpeg -hide_banner -loglevel error -y -ss 4.5 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
still() { # name time
  run still --at "$2" --json > s.json
  cp "$(jq -r .output s.json)" "$OUT/$1.png"
}
still plain 0.5s
still outline 1.5s
still shadow 2.5s
still box 3.5s
still all 4.5s
# Values past the limits, for the "limits" section: the first copy breaks three rules, the second leaves too little room.
sed -e 's/width: 4, color: black/width: 60, color: black/' \
    -e 's/shadow: {x: 4, y: 4, color: "#000000C0"}/shadow: {x: 0, y: 0}/' \
    -e 's/position: bottom-center/position: center-bottom/' edit.dalcy.yaml > bad.dalcy.yaml
# The page says exit code 1 here and 0 below; any other status stops the build.
status=0
run check -p bad.dalcy.yaml > bad-check.txt 2>&1 || status=$?
[ "$status" -eq 1 ] || { echo "check of bad.dalcy.yaml exited $status, want 1" >&2; exit 1; }
cp bad-check.txt "$OUT/bad-check.txt"
sed -e 's/margin: 32/margin: 130/' -e 's/padding: 16/padding: 60/' edit.dalcy.yaml > crowded.dalcy.yaml
status=0
run check -p crowded.dalcy.yaml > crowded-check.txt 2>&1 || status=$?
[ "$status" -eq 0 ] || { echo "check of crowded.dalcy.yaml exited $status, want 0" >&2; exit 1; }
cp crowded-check.txt "$OUT/crowded-check.txt"
