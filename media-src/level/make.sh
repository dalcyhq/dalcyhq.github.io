set -eu
cd "$WORK"

# The Calm Sea and a Golden Sky, Atlantic Ambience. Download the 3840×2160 source as $SRC/pexels-7358099.mp4.
# https://www.pexels.com/video/the-calm-sea-and-a-golden-sky-7358099/
ffmpeg -hide_banner -loglevel error -nostdin -y -threads 2 -filter_threads 1 \
  -ss 2 -i "$SRC/pexels-7358099.mp4" -t 3 -vf 'rotate=2.5*PI/180' -an \
  -c:v libx264 -threads 2 -crf 14 -preset ultrafast tilted.mp4

cat > edit.dalcy.yaml <<'YAML'
version: 1
output: {file: out.mp4, size: 1920x1080, fps: 25}
media: {sea: tilted.mp4}
tracks:
  - name: main
    kind: video
    clips:
      - {id: horizon, media: sea, in: 0f, out: 75f}
YAML

run level --clip horizon --water-horizon --json > "$OUT/level.json"
plan=$(jq -er '.plan | select(length > 0)' "$OUT/level.json")
run render -o before.mp4 --report --json > before.json
run render --plan "$plan" --report --json > after.json
before=$(jq -er .output before.json)
after=$(jq -er .output after.json)
jq -e .pass "$(jq -er .verify_report before.json)" "$(jq -er .verify_report after.json)" > /dev/null

ffmpeg -hide_banner -loglevel error -nostdin -y -threads 2 -i "$before" -threads 2 -i "$after" \
  -filter_complex_threads 1 -filter_complex '[0:v]scale=640:360[l];[1:v]scale=640:360[r];[l][r]hstack=shortest=1,split[mp4][webm]' \
  -map '[mp4]' -an -c:v libx264 -threads 2 -crf 23 -preset fast -movflags +faststart "$OUT/compare.mp4" \
  -map '[webm]' -an -c:v libvpx-vp9 -threads 2 -crf 31 -b:v 0 "$OUT/compare.webm"
ffmpeg -hide_banner -loglevel error -nostdin -y -ss 1 -i "$OUT/compare.mp4" \
  -frames:v 1 -q:v 3 -threads 1 "$OUT/poster.jpg"
