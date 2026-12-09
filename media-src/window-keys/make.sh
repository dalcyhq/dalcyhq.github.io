set -euo pipefail
cd "$WORK"
run check | tee check.txt
cp check.txt "$OUT/check.txt"
run render --json > render.json
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy -an "$OUT/cut.mp4"   # the site copy has no sound track
ffmpeg -hide_banner -loglevel error -y -ss 1.5 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
still() { # name time
  run still --at "$2" --json > s.json
  cp "$(jq -r .output s.json)" "$OUT/$1.png"
}
still start 0.1s
still middle 1.5s
still end 2.9s
run verify out.mp4 > "$OUT/verify.txt"
# Three variants of the project, for the "limits" section. Each page text names the exit status the build got here.
expect() { # status file command...
  local want=$1 file=$2; shift 2
  local status=0
  "$@" > "$file" 2>&1 || status=$?
  [ "$status" -eq "$want" ] || { echo "$* exited $status, want $want" >&2; exit 1; }
}
# 1. the window runs out of the picture at the end of the clip: x reaches 700, and 700 + 300 is more than 960
sed -e 's/value: 660/value: 700/' edit.dalcy.yaml > outside.dalcy.yaml
expect 1 outside-check.txt run check -p outside.dalcy.yaml
cp outside-check.txt "$OUT/outside-check.txt"
# 2. a qualifier on the same mask
sed -e 's/^                window:$/                qualifier: {hue: [170, 250], sat: [0.05, 1]}\n                window:/' edit.dalcy.yaml > qualifier.dalcy.yaml
expect 1 qualifier-check.txt run check -p qualifier.dalcy.yaml
cp qualifier-check.txt "$OUT/qualifier-check.txt"
# 3. keys that all have one value: check passes, verify warns
sed -e 's/value: 660/value: 0/' edit.dalcy.yaml > still.dalcy.yaml
expect 0 still-check.txt run check -p still.dalcy.yaml
run render --json -p still.dalcy.yaml > still-render.json
expect 0 still-verify.txt run verify -p still.dalcy.yaml out.mp4
cp still-verify.txt "$OUT/still-verify.txt"
# A hard-edged window (no feather) whose edge sits between pixels: x runs from 100 to 124 over 72 frames, a third of a
# pixel a frame, so clip frame 1 has the edge at 100.33 and frame 2 at 100.67. Column 100 is where the two differ.
for t in 0.05s 0.09s; do
  run still --at "$t" -p snap.dalcy.yaml --json > s.json
  cp "$(jq -r .output s.json)" "snap-$t.png"
  run still --at "$t" -p plain.dalcy.yaml --json > s.json
  cp "$(jq -r .output s.json)" "plain-$t.png"
  python3 -I columns.py "snap-$t.png" "plain-$t.png" > "$OUT/columns-$t.txt"
  ffmpeg -hide_banner -loglevel error -y -i "snap-$t.png" -vf "crop=12:8:94:196,scale=480:320:flags=neighbor" -frames:v 1 "$OUT/snap-$t.png"
done
