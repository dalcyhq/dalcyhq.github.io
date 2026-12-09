set -eu
cd "$WORK"
"$DALCY" check
"$DALCY" still --at 4s --json > still.json
"$DALCY" sheet --json > sheet.json
"$DALCY" scope --at 4s --json > scope.json
"$DALCY" render --range 3s-6s --draft --json > draft.json
"$DALCY" render > /dev/null
cp "$(jq -r .output still.json)" "$OUT/still-4s.png"
cp "$(jq -r .output sheet.json)" sheet-full.png
ffmpeg -hide_banner -loglevel error -y -i sheet-full.png -vf scale=1280:-1 "$OUT/sheet.png"
cp "$(jq -r .waveform scope.json)" "$OUT/scope-waveform.png"
cp "$(jq -r .vectorscope scope.json)" "$OUT/scope-vectorscope.png"
ffmpeg -hide_banner -loglevel error -y -i "$(jq -r .output draft.json)" -c copy -an "$OUT/draft.mp4"   # the site copy has no sound track
ffmpeg -hide_banner -loglevel error -y -ss 1.5 -i "$OUT/draft.mp4" -frames:v 1 "$OUT/draft-poster.jpg"
cut -c1-300 .dalcy/graph.txt | head -3 > "$OUT/graph-head.txt"
jq -c '.tiles[0:4]' sheet.json > "$OUT/sheet-tiles.json"
