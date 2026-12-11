set -eu -o pipefail
: "${DALCY_WHISPER_MODEL:?set DALCY_WHISPER_MODEL to a multilingual whisper.cpp model}"
cd "$WORK"

for lang in en ja; do
  frames=179
  if [ "$lang" = ja ]; then frames=220; fi
  cat > "$lang.dalcy.yaml" <<YAML
version: 1
output: {file: out-$lang.mp4, size: 640x360, fps: 25}
media: {speech: source-$lang.mp4}
tracks:
  - name: main
    kind: video
    clips:
      - {id: speech, media: speech, in: 0f, out: ${frames}f}
YAML
  run tighten --clip speech --language "$lang" -p "$lang.dalcy.yaml" --json > "$OUT/plan-$lang.json"
  plan=$(jq -er '.plan | select(length > 0)' "$OUT/plan-$lang.json")
  run render -p "$lang.dalcy.yaml" -o "before-$lang.mp4" --report
  run render -p "$lang.dalcy.yaml" --plan "$plan" -o "after-$lang.mp4" --report
  jq -e .pass "before-$lang.verify.json" "after-$lang.verify.json"
  for stage in before after; do
    name=$stage-$lang
    ffmpeg -hide_banner -loglevel error -y -i "$name.mp4" -c copy -movflags +faststart "$OUT/$name.mp4"
    ffmpeg -hide_banner -loglevel error -y -i "$name.mp4" -c:v libvpx-vp9 -b:v 0 -crf 36 \
      -threads 2 -c:a libopus -b:a 64k "$OUT/$name.webm"
    cp "$name.vtt" "$OUT/$name.vtt"
    duration=$(awk -v frames="$frames" 'BEGIN { print frames / 25 }')
    color=0xf3aa67
    if [ "$stage" = after ]; then color=0x71e8c1; fi
    ffmpeg -hide_banner -loglevel error -y -i "$name.mp4" -filter_complex_threads 1 \
      -filter_complex "color=0x182638:s=640x360:r=25:d=1[bg];\
[0:a]aformat=channel_layouts=mono,apad=whole_dur=$duration,\
showwavespic=s=592x216:colors=$color:scale=sqrt,format=rgba[wave];[bg][wave]overlay=24:65" \
      -frames:v 1 -q:v 4 -threads 1 "$OUT/$name.jpg"
  done
done

# Use the same time scale for both traces on the feature card.
ffmpeg -hide_banner -loglevel error -y -i "$OUT/before-ja.jpg" -i "$OUT/after-ja.jpg" \
  -filter_complex_threads 1 -filter_complex \
  '[0:v]crop=640:180:0:90[before];[1:v]crop=640:180:0:90[after];[before][after]vstack' \
  -frames:v 1 -q:v 4 -threads 1 "$OUT/poster.jpg"
