set -eu
cd "$WORK"
run probe media/ship.mp4 media/celia.mp4 media/thom.mp4 > probe.txt
run check
run render --report --json > render.json
run graph > graph.txt
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy -an "$OUT/cut.mp4"   # the site copy has no sound track
ffmpeg -hide_banner -loglevel error -y -ss 1.5 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
