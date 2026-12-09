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
# every kind the guide lists: one project with a clip per kind, one still in the middle of each blend
run guide project > guide-project.txt
sed -n '/^## Transition kinds/,/^## Ops/p' guide-project.txt | grep '^`' | tr -d '` ' | tr ',' '\n' > guide-kinds.txt
# a dalcy from ac84be7 on lists 59 names: the 58 below and, last, `custom`, which needs a formula (media-src/transitions-custom)
[ "$(wc -l < guide-kinds.txt)" -eq 59 ] && [ "$(tail -n 1 guide-kinds.txt)" = custom ] || { echo "the guide does not list 58 kinds and custom last" >&2; exit 1; }
grep -vx custom guide-kinds.txt > kinds.txt
count=$(wc -l < kinds.txt)
[ "$count" -eq 58 ] || { echo "the guide lists $count kinds besides custom, not 58" >&2; exit 1; }
cp kinds.txt "$OUT/all-kinds-list.txt"
{
  printf 'version: 1\n\noutput:\n  file: all.mp4\n  size: 480x200\n  fps: 24\n  video: {codec: h264, crf: 30, preset: ultrafast}\n\n'
  printf 'media:\n  ship: media/ship.mp4\n  celia: media/celia.mp4\n  thom: media/thom.mp4\n\n'
  printf 'tracks:\n  - name: main\n    kind: video\n    clips:\n      - {id: c0, media: ship, in: 0.5s, out: 1.5s}\n'
  n=0
  while read -r k; do
    n=$((n+1))
    case $((n % 3)) in 0) m="ship, in: 0.5s, out: 1.5s";; 1) m="celia, in: 1s, out: 2s";; 2) m="thom, in: 2s, out: 3s";; esac
    printf '      - {id: c%d, media: %s, transition: {kind: %s, length: 6f}}\n' "$n" "$m" "$k"
  done < kinds.txt
} > all.dalcy.yaml
cp all.dalcy.yaml "$OUT/all.dalcy.yaml"
run check -p all.dalcy.yaml | tee all-check.txt
cp all-check.txt "$OUT/all-check.txt"
: > all-kinds.txt
mkdir -p tiles
n=0
while read -r k; do
  n=$((n+1))
  t=$(awk -v n="$n" 'BEGIN{printf "%.3f", 0.75*n+0.125}')   # a transition of 6f starts at 18n frames; its middle is frame 18n+3
  run still --at ${t}s -p all.dalcy.yaml --json > s.json
  frame=$(jq -r .frame s.json)
  [ "$frame" -eq $((18*n+3)) ] || { echo "$k: still at ${t}s is frame $frame, not $((18*n+3))" >&2; exit 1; }
  [ "$(jq '[.diagnostics[]? | select(.severity != "warning" or .code != "clip_count")] | length' s.json)" -eq 0 ] || { echo "$k: unexpected diagnostics in still output" >&2; exit 1; }
  png=$(jq -r .output s.json)
  [ -s "$png" ] || { echo "$k: no still at $png" >&2; exit 1; }
  printf '%s\t%s\t%ss\n' "$k" "$frame" "$t" >> all-kinds.txt
  ffmpeg -hide_banner -loglevel error -y -i "$png" -vf "drawtext=fontfile=/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf:text='$n $k':fontcolor=white:fontsize=22:box=1:boxcolor=black@0.7:boxborderw=5:x=8:y=8" -frames:v 1 "tiles/t$(printf %02d $n).png"
done < kinds.txt
[ "$(wc -l < all-kinds.txt)" -eq 58 ] || { echo "not 58 stills" >&2; exit 1; }
cp all-kinds.txt "$OUT/all-kinds.txt"
ffmpeg -hide_banner -loglevel error -y -framerate 1 -i tiles/t%02d.png -vf "tile=5x12:padding=4:color=black" -frames:v 1 -q:v 4 "$OUT/all-kinds.jpg"
[ -s "$OUT/all-kinds.jpg" ]
# a kind that is refused on a video track above the first, and kinds that are allowed on upper tracks and audio tracks
rc=0; run check -p refuse.dalcy.yaml > refuse-check.txt 2>&1 || rc=$?
[ "$rc" -eq 1 ] && [ -s refuse-check.txt ] || { echo "refuse check exited $rc" >&2; exit 1; }
cp refuse-check.txt "$OUT/refuse-check.txt"
run check -p allowed.dalcy.yaml | tee allowed-check.txt
[ -s allowed-check.txt ]
cp allowed-check.txt "$OUT/allowed-check.txt"
cp refuse.dalcy.yaml allowed.dalcy.yaml "$OUT/"
