set -eu
cd "$WORK"
for v in a b; do
  "$DALCY" check -p $v.dalcy.yaml | tee check-$v.txt
  "$DALCY" render -p $v.dalcy.yaml --json > render-$v.json
  "$DALCY" sheet -p $v.dalcy.yaml --json > sheet-$v.json
  ffmpeg -hide_banner -loglevel error -y -i "$(jq -r .output sheet-$v.json)" -vf scale=1280:-1 "$OUT/sheet-$v.png"
  for t in 3.5 4.5; do
    "$DALCY" still --at ${t}s -p $v.dalcy.yaml --json > s.json
    cp "$(jq -r .output s.json)" "$OUT/still-$v-${t}s.png"
  done
  jq -c '[.tiles[] | {time_s, frame, clip}]' sheet-$v.json > "$OUT/tiles-$v.json"
  cp check-$v.txt "$OUT/check-$v.txt"
done
ffmpeg -hide_banner -loglevel error -y -i out-effect-first.mp4 -c copy -an "$OUT/effect-first.mp4"
ffmpeg -hide_banner -loglevel error -y -i out-cut-first.mp4 -c copy -an "$OUT/cut-first.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 4.5 -i out-effect-first.mp4 -frames:v 1 "$OUT/poster-effect-first.jpg"
ffmpeg -hide_banner -loglevel error -y -ss 4.5 -i out-cut-first.mp4 -frames:v 1 "$OUT/poster-cut-first.jpg"
