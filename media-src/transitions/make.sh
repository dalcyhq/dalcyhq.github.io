set -eu -o pipefail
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
# the eight newer kinds: one project, one still in the middle of each blend (clips start 3 s apart minus 0.5 s)
run check -p kinds.dalcy.yaml | tee kinds-check.txt
cp kinds-check.txt "$OUT/kinds-check.txt"
for t in 2.75 5.25 7.75 10.25; do
  run still --at ${t}s -p kinds.dalcy.yaml --json > k.json
  cp "$(jq -r .output k.json)" "$OUT/kinds-${t}s.png"
done
