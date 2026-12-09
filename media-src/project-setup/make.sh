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
# A copy that still starts with the old key `dalcy: 1`. The page says exit code 1 here; any other status stops the build.
sed -e 's/^version: 1$/dalcy: 1/' ../final.dalcy.yaml > old.dalcy.yaml
status=0
run check -p old.dalcy.yaml > ../old-check.txt 2>&1 || status=$?
[ "$status" -eq 1 ] || { echo "check of old.dalcy.yaml exited $status, want 1" >&2; exit 1; }
cp ../old-check.txt "$OUT/old-check.txt"
