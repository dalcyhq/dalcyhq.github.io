set -eu
cd "$WORK"
run check
run render --report --json > render.json
run measure out.mp4 > "$OUT/measure.json"
run verify out.mp4 > "$OUT/verify-ok.txt"
jq '.file = "out.mp4"' out.verify.json > "$OUT/verify-render.json"
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -t 8 -c copy short.mp4
set +e
run verify short.mp4 2>&1 | sed "s|$WORK/||" > "$OUT/verify-truncated.txt"
echo "exit ${PIPESTATUS[0]}" >> "$OUT/verify-truncated.txt"
set -e
ffmpeg -hide_banner -loglevel error -y -i out.sheet.png -vf scale=1280:-1 "$OUT/sheet.png"
ffmpeg -hide_banner -loglevel error -y -ss 7 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
# The same project rendered in a fresh folder, without and with --report. Each run starts with no earlier render.
for mode in plain report; do
  mkdir "$mode"
  cp edit.dalcy.yaml "$mode/"
  ln -s "$WORK/media" "$mode/media"
done
cd plain
run render > ../plain.out 2>/dev/null
ls -A . .dalcy > ../plain.files
cd ../report
run render --report > ../report.out 2>/dev/null
ls -A . .dalcy > ../report.files
cd ..
sed "s|$WORK/[a-z]*/||" plain.out > "$OUT/render-plain.txt"
sed "s|$WORK/[a-z]*/||" report.out > "$OUT/render-report.txt"
cp plain.files "$OUT/files-plain.txt"
cp report.files "$OUT/files-report.txt"
# --report is refused with --range or --draft, before anything is rendered.
for args in "--report --range 0s-3s" "--report --draft"; do
  status=0
  run render $args > refuse.out 2>&1 || status=$?
  [ "$status" -eq 1 ] || { echo "render $args exited $status, want 1" >&2; exit 1; }
  cat refuse.out
done > "$OUT/refusals.txt"
want='dalcy: --report only goes with a full render: it cannot be used with --range or --draft'
[ "$(sort -u "$OUT/refusals.txt")" = "$want" ] || { echo "unexpected refusal text" >&2; exit 1; }
