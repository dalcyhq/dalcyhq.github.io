set -eu
cd "$WORK"
"$DALCY" check
"$DALCY" render --json > render.json
"$DALCY" graph > graph.txt
cp out.mp4 "$OUT/cut.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 1.5 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
