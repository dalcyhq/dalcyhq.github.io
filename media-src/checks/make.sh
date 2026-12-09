set -eu
cd "$WORK"
"$DALCY" check
"$DALCY" render --json > render.json
"$DALCY" measure out.mp4 > "$OUT/measure.json"
"$DALCY" verify out.mp4 > "$OUT/verify-ok.txt"
jq '.file = "out.mp4"' out.verify.json > "$OUT/verify-render.json"
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -t 8 -c copy short.mp4
set +e
"$DALCY" verify short.mp4 2>&1 | sed "s|$WORK/||" > "$OUT/verify-truncated.txt"
echo "exit ${PIPESTATUS[0]}" >> "$OUT/verify-truncated.txt"
set -e
ffmpeg -hide_banner -loglevel error -y -i out.sheet.png -vf scale=1280:-1 "$OUT/sheet.png"
ffmpeg -hide_banner -loglevel error -y -ss 7 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
