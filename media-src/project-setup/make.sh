set -eu
cd "$WORK"
rm -f media   # this page starts from a folder of shots, not from a project
mkdir shots
cp "$SRC/ship.mp4" "$SRC/celia.mp4" "$SRC/thom.mp4" shots/
cd shots
cp ../ops.json ops.json
run init . ship.mp4 celia.mp4 thom.mp4 --size 960x400 --json > ../init.json
cp edit.dalcy.yaml ../starter.dalcy.yaml
run check | tee ../check-before.txt
REV=$(run check --json | jq -r .revision)
run edit plan --base "$REV" --ops ops.json --json > ../plan.json
PLAN=$(jq -r .plan ../plan.json)
run edit apply --plan "$PLAN" --json > ../apply.json
run check | tee ../check-after.txt
cp edit.dalcy.yaml ../final.dalcy.yaml
run render --json > ../render.json
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c:v libx264 -crf 26 -preset slow -an -movflags +faststart "$OUT/cut.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 4.5 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
cp ../starter.dalcy.yaml "$OUT/starter.dalcy.yaml.txt"
cp ../final.dalcy.yaml "$OUT/final.dalcy.yaml.txt"
cp ../check-before.txt ../check-after.txt "$OUT/"
jq '.' ../init.json > "$OUT/init.json"
jq '.' ../plan.json > "$OUT/plan.json"
jq '.' ../apply.json > "$OUT/apply.json"
