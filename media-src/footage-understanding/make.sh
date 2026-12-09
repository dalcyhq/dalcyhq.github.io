set -eu
cd "$WORK"
# SRC for this page is the folder holding interview.mp4 (see tools/render-media.sh).
"$DALCY" silence --noise -30 --min 0.25 --json media/interview.mp4 > silence.json
"$DALCY" scenes --json media/interview.mp4 > scenes.json
jq '[.silence[] | [(.from*100|round/100), (.to*100|round/100)]]' -c silence.json > "$OUT/silence.json"
jq '[.scenes[] | {at: (.at*100|round/100), score}]' -c scenes.json > "$OUT/scenes.json"
"$DALCY" check | tee "$OUT/check.txt"
"$DALCY" render --range 0s-12s --json > range.json
ffmpeg -hide_banner -loglevel error -y -i "$(jq -r .output range.json)" -c:v libx264 -crf 28 -preset slow -c:a aac -b:a 64k -movflags +faststart "$OUT/cut.mp4"
ffmpeg -hide_banner -loglevel error -y -t 12 -i captions.srt "$OUT/captions.vtt"
"$DALCY" still --at 2s --json > s.json
cp "$(jq -r .output s.json)" "$OUT/still-2s.png"
ffmpeg -hide_banner -loglevel error -y -ss 2 -i "$OUT/cut.mp4" -frames:v 1 "$OUT/poster.jpg"
head -16 captions.srt > "$OUT/captions-head.srt.txt"
