set -eu
cd "$WORK"
"$DALCY" check | tee check.txt
"$DALCY" render --json > render.json
cp out.mp4 "$OUT/cut.mp4"
cp captions.vtt "$OUT/captions.vtt"
cp check.txt "$OUT/check.txt"
for t in 0.75 1.25 2.0 2.75; do
  "$DALCY" still --at ${t}s --json > s.json
  cp "$(jq -r .output s.json)" "$OUT/title-${t}s.png"
done
ffmpeg -hide_banner -loglevel error -y -ss 1.5 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
"$DALCY" measure out.mp4 | jq '{duration_s, frames, loudness}' > "$OUT/measure.json"
