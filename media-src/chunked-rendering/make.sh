set -eu -o pipefail
cd "$WORK"
run check | tee check.txt
cp check.txt "$OUT/check.txt"
# One pass and three parts of the same project, with a lossless encode so that frames can be compared exactly.
sed -e 's/crf: 26, preset: slow/crf: 0, preset: ultrafast/' -e 's/file: out.mp4/file: single.mp4/' edit.dalcy.yaml > single.dalcy.yaml
sed -e 's/file: single.mp4/file: chunked.mp4/' single.dalcy.yaml > chunked.dalcy.yaml
run render -p single.dalcy.yaml --json > single.json
run render -p chunked.dalcy.yaml --chunks 3 --jobs 2 --json > chunked-lossless.json
for k in single chunked; do
  ffmpeg -hide_banner -loglevel error -i $k.mp4 -map 0:v -f framemd5 - | grep -v '^#' | cut -d, -f6 > $k.frames
  ffmpeg -hide_banner -loglevel error -i $k.mp4 -map 0:a -f md5 - > $k.audio
done
{ echo "frames: $(wc -l < single.frames) in one pass, $(wc -l < chunked.frames) in 3 parts"
  echo "picture hashes identical: $(cmp -s single.frames chunked.frames && echo yes || echo no)"
  echo "sound identical: $(cmp -s single.audio chunked.audio && echo yes || echo no)"; } > "$OUT/identity.txt"
grep -q 'picture hashes identical: yes' "$OUT/identity.txt" && grep -q 'sound identical: yes' "$OUT/identity.txt" \
  || { echo "lossless comparison differs" >&2; exit 1; }
# The page's own render: the project as written, in 3 parts.
run render --chunks 3 --jobs 2 --report --json > render.json
run verify --json out.mp4 > verify.json
jq -r '.checks[] | "\(.status)  \(.name): \(.detail // .message)"' verify.json > "$OUT/verify.txt"
[ "$(jq '.checks | length' verify.json)" = 8 ] && [ "$(jq '[.checks[] | select(.status == "pass")] | length' verify.json)" = 8 ] \
  || { echo "verify must give exactly 8 checks, all pass" >&2; exit 1; }
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy -an "$OUT/cut.mp4"   # the site copy has no sound track
ffmpeg -hide_banner -loglevel error -y -ss 5 -i out.mp4 -frames:v 1 -q:v 4 "$OUT/poster.jpg"
# The contact sheet the chunked render wrote.
ffmpeg -hide_banner -loglevel error -y -i out.sheet.png -vf scale=1280:-1 "$OUT/sheet.png"
# Two refusals, each printed with its exit status.
{ for args in "--chunks 8" "--chunks 2 --range 0-5"; do
    echo "\$ dalcy render $args"
    run render $args > refuse.out 2>&1 && rc=0 || rc=$?
    cat refuse.out; echo "exit $rc"
    [ "$rc" = 1 ] || { echo "expected exit 1, got $rc" >&2; exit 1; }
  done; } > "$OUT/refusals.txt"
