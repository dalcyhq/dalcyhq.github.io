set -eu
cd "$WORK"
# edit.dalcy.yaml is the file an agent wrote (see agents.html), copied unchanged. This replays the commands it ran.
rm -f attempt-1.dalcy.yaml
run probe media/ship.mp4 media/celia.mp4 media/thom.mp4 media/music.mp3 > probe.txt
run check > "$OUT/check.txt"
run still --at 1s --json > still1.json
run still --at 3.75s --json > still2.json
run sheet --json > sheet.json
run render --report --json > render.json
cp edit.dalcy.yaml "$OUT/edit.dalcy.yaml"
cp out.verify.json "$OUT/out.verify.json"
ffmpeg -hide_banner -loglevel error -y -i "$(jq -r .output sheet.json)" -vf scale=1280:-1 -q:v 4 "$OUT/sheet.jpg"
ffmpeg -hide_banner -loglevel error -y -i "$(jq -r .output still1.json)" -vf scale=960:-1 -q:v 4 "$OUT/still-1s.jpg"
ffmpeg -hide_banner -loglevel error -y -i "$(jq -r .output still2.json)" -vf scale=960:-1 -q:v 4 "$OUT/still-3.75s.jpg"
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -vf scale=960:-2 -c:v libx264 -crf 28 -preset slow -an "$OUT/cut.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 1 -i out.mp4 -frames:v 1 -vf scale=960:-1 -q:v 4 "$OUT/poster.jpg"
