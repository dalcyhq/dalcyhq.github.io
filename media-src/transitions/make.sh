set -eu
cd "$WORK"
run check | tee check.txt
run render --json > render.json
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy -an "$OUT/cut.mp4"   # the site copy has no sound track
cp check.txt "$OUT/check.txt"
ffmpeg -hide_banner -loglevel error -y -ss 1.5 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
run still --at 2.75s --json > s1.json
run still --at 5.25s --json > s2.json
cp "$(jq -r .output s1.json)" "$OUT/dissolve-2.75s.png"
cp "$(jq -r .output s2.json)" "$OUT/wipe-5.25s.png"
