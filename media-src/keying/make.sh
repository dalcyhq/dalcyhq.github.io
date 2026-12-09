set -eu
cd "$WORK"
for p in plate chroma wrong luma; do
  run check -p $p.dalcy.yaml | tee check-$p.txt
  run render -p $p.dalcy.yaml --json > render-$p.json
done
# The comparison clip: the plate as shot on the left, the keyed result on the right. No sound.
ffmpeg -hide_banner -loglevel error -y -i plate.mp4 -i chroma.mp4 -filter_complex "[0:v][1:v]hstack" \
  -c:v libx264 -crf 28 -preset slow -an -movflags +faststart "$OUT/chroma-compare.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 1 -i "$OUT/chroma-compare.mp4" -frames:v 1 "$OUT/chroma-compare-1s.png"
ffmpeg -hide_banner -loglevel error -y -ss 1 -i "$OUT/chroma-compare.mp4" -frames:v 1 -q:v 4 "$OUT/poster.jpg"
run still --at 1s -p luma.dalcy.yaml --json > still-luma.json
cp "$(jq -r .output still-luma.json)" "$OUT/luma-1s.png"
run still --at 1s -p wrong.dalcy.yaml --json > still-wrong.json
cp "$(jq -r .output still-wrong.json)" "$OUT/wrong-1s.png"
# verify reports key_coverage: the good key, the luma key, and the key that finds nothing.
for p in chroma luma wrong; do
  run verify -p $p.dalcy.yaml --json $p.mp4 > verify-$p.json || true
  jq -r '.checks[] | select(.name == "key_coverage") | "\(.status)  \(.name): \(.message)"' verify-$p.json > "$OUT/coverage-$p.txt"
done
cp check-chroma.txt "$OUT/check.txt"
