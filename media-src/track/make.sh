set -euo pipefail
shopt -s inherit_errexit   # a failure inside $(...) stops the build too
cd "$WORK"
# Every dalcy run stops the build on a nonzero exit status, and every text file a page quotes is checked to be
# non-empty. A run that must end with another status goes through expect, which wants that exact status and a phrase of
# the diagnostic, so another message cannot stand in for the one the page names.
nonempty() { [ -s "$1" ] || { echo "$1 is empty" >&2; exit 1; }; }
expect() { # status file phrase command...
  local want=$1 file=$2 phrase=$3; shift 3
  local status=0
  "$@" > "$file" 2>&1 || status=$?
  [ "$status" -eq "$want" ] || { echo "$* exited $status, want $want" >&2; exit 1; }
  nonempty "$file"
  grep -qF -- "$phrase" "$file" || { echo "$file lacks: $phrase" >&2; exit 1; }
}
variant() { # name sed-expression [source]: the project with one change, which must change it
  local src=${3:-follow.dalcy.yaml}
  sed -e "$2" "$src" > "$1.dalcy.yaml"
  cmp -s "$src" "$1.dalcy.yaml" && { echo "$1.dalcy.yaml equals $src" >&2; exit 1; }
  return 0
}
run check -p follow.dalcy.yaml > check.txt
nonempty check.txt
cp check.txt "$OUT/check.txt"
run render -p follow.dalcy.yaml --json > render.json
nonempty render.json
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy -an "$OUT/cut.mp4"   # the site copy has no sound track
nonempty "$OUT/cut.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 1 -i out.mp4 -frames:v 1 -q:v 4 "$OUT/poster.jpg"
nonempty "$OUT/poster.jpg"
run verify -p follow.dalcy.yaml out.mp4 > verify.txt
nonempty verify.txt
cp verify.txt "$OUT/verify.txt"
grep -q '^pass window_motion' verify.txt || { echo "window_motion did not pass" >&2; exit 1; }
# Stills of the followed project, and of the same project with the window's exposure at 0, which differs from it only by the window.
variant base 's/exposure: 0.5/exposure: 0/'
still() { # name time project
  run still --at "$2" -p "$3" --json > still.json
  nonempty still.json
  cp "$(jq -er .output still.json)" "$1.png"
  nonempty "$1.png"
  cp still.json "$1.json"
  jq -er .frame still.json > "$1.frame"   # the frame dalcy chose for that time, which measure.py reads
  nonempty "$1.frame"
}
still follow-0 0s follow.dalcy.yaml;   still base-0 0s base.dalcy.yaml
still follow-1 1s follow.dalcy.yaml;   still base-1 1s base.dalcy.yaml
still follow-2 2s follow.dalcy.yaml;   still base-2 2s base.dalcy.yaml
still follow-29 2.9s follow.dalcy.yaml; still base-29 2.9s base.dalcy.yaml
for n in 0 1 2 29; do cp "follow-$n.png" "$OUT/follow-$n.png"; done
jq -e 'del(.output)' follow-29.json > "$OUT/still-29.json"   # frame 70 and the off-grid warning, without the build's path
nonempty "$OUT/still-29.json"
# The page says the file has 12 points, 0.25 s apart, and that the point is never closer than 48 pixels to the top.
[ "$(jq '.points | length' head.track.json)" -eq 12 ] || { echo "head.track.json is not 12 points" >&2; exit 1; }
jq -e '[.points[].t] == [range(12) | . * 0.25]' head.track.json > /dev/null || { echo "points are not 0.25 s apart" >&2; exit 1; }
[ "$(jq '[.points[].y] | min' head.track.json)" -eq 48 ] || { echo "the smallest y is not 48" >&2; exit 1; }
python3 -I measure.py head.track.json > measure.txt
nonempty measure.txt
cp measure.txt "$OUT/measure.txt"
# The same track as one point for every frame: how many frames each curve names in the render's filter graph.
python3 -I perframe.py head.track.json 72 > frames.track.json
nonempty frames.track.json
[ "$(jq '.points | length' frames.track.json)" -eq 72 ] || { echo "frames.track.json is not 72 points" >&2; exit 1; }
variant frames 's/head.track.json/frames.track.json/'
curveframes() { # graph-file axis(x|y): the distinct frame numbers in that curve of the window; fails when it finds none
  local line n
  line=$(grep -m1 'st(2,' "$1")
  if [ "$2" = x ]; then line=$(echo "$line" | sed 's/st(3,.*//'); else line=$(echo "$line" | sed 's/.*st(3,//; s/st(4,.*//'); fi
  n=$(echo "$line" | grep -o 'round(T\*24)+0),[0-9]*' | sed 's/.*,//' | sort -n | uniq | wc -l)
  [ "$n" -gt 0 ] || { echo "no frames in the $2 curve of $1" >&2; exit 1; }
  echo "$n"
}
run graph -p follow.dalcy.yaml > graph-sparse.txt
run graph -p frames.dalcy.yaml > graph-frames.txt
nonempty graph-sparse.txt; nonempty graph-frames.txt
sx=$(curveframes graph-sparse.txt x); sy=$(curveframes graph-sparse.txt y)
fx=$(curveframes graph-frames.txt x); fy=$(curveframes graph-frames.txt y)
{
  echo "head.track.json, 12 points: x curve names $sx frames, y curve names $sy"
  echo "frames.track.json, 72 points: x curve names $fx frames, y curve names $fy"
} > keys.txt
cp keys.txt "$OUT/keys.txt"
# Refusals. Each variant changes the one thing the page names.
variant missing 's/head.track.json/absent.track.json/g'
expect 1 missing-check.txt "is not a readable file" run check -p missing.dalcy.yaml
cp missing-check.txt "$OUT/missing-check.txt"
: > empty.track.json
variant empty 's/head.track.json/empty.track.json/g'
expect 1 empty-check.txt "is empty" run check -p empty.dalcy.yaml
cp empty-check.txt "$OUT/empty-check.txt"
printf '{"points": [{"t": 0, "x": 357, "y": 66}, {"t": 0.25, "x": 363' > broken.track.json
variant broken 's/head.track.json/broken.track.json/g'
expect 1 broken-check.txt "is not valid" run check -p broken.dalcy.yaml
cp broken-check.txt "$OUT/broken-check.txt"
python3 -I - > many.track.json <<'PY'
import json
print(json.dumps({"points": [{"t": i / 1000, "x": 400, "y": 60 + (i % 2)} for i in range(20001)]}))
PY
variant many 's/head.track.json/many.track.json/g'
expect 1 many-check.txt "has 20001 points; it needs 2 to 20000" run check -p many.dalcy.yaml
cp many-check.txt "$OUT/many-check.txt"
# A window the track takes out of the picture: 190 pixels high, centred on a point 49 pixels from the top.
variant outside 's/h: 90/h: 190/'
expect 1 outside-check.txt "where \`follow\` with head.track.json puts it" run check -p outside.dalcy.yaml
cp outside-check.txt "$OUT/outside-check.txt"
# A window of a layer.add op, which cannot follow: the project plus one op whose window follows.
{
  cat follow.dalcy.yaml
  cat <<'YAML'

ops:
  - op: layer.add
    id: lift
    from: 0s
    to: 3s
    effects:
      - color:
          exposure: 0.5
          mask:
            window: {shape: ellipse, w: 100, h: 90, feather: 15, follow: {file: head.track.json}}
YAML
} > layeradd.dalcy.yaml
expect 1 layeradd-check.txt "only a clip's window can follow a track" run check -p layeradd.dalcy.yaml
cp layeradd-check.txt "$OUT/layeradd-check.txt"
# x with follow
variant withx 's/^\(  *\)follow: {file: head.track.json, offset/\1x: 100\n\1follow: {file: head.track.json, offset/'
expect 1 withx-check.txt "x and y come from \`follow\`; leave them out" run check -p withx.dalcy.yaml
cp withx-check.txt "$OUT/withx-check.txt"
# Clips that are too long: one of 100800 frames (4200 s at 24 fps), and 200 s (4800 frames) of a jagged track that needs more than 1000 keys.
cat > long.dalcy.yaml <<'YAML'
version: 1

output:
  file: out.mp4
  size: 960x400
  fps: 24
  video: {codec: h264, crf: 26, preset: slow}

tracks:
  - name: label
    kind: video
    clips:
      - id: label
        text: "WALKER"
        style: {font: "DejaVu Sans:bold", size: 36, color: white}
        at: 0s
        length: 4200s
        effects:
          - transform:
              follow: {file: head.track.json}
YAML
expect 1 long-check.txt "is too long to follow head.track.json; the most is 100000 frames" run check -p long.dalcy.yaml
cp long-check.txt "$OUT/long-check.txt"
python3 -I - > jagged.track.json <<'PY'
import json, random
random.seed(7)
print(json.dumps({"points": [{"t": i / 24, "x": round(400 + random.uniform(-40, 40), 2), "y": 100} for i in range(4800)]}))
PY
sed -e 's/length: 4200s/length: 200s/' -e 's/head.track.json/jagged.track.json/' long.dalcy.yaml > jagged.dalcy.yaml
expect 1 jagged-check.txt "keys to stay within 0.5px of its points; the most is 1000" run check -p jagged.dalcy.yaml
cp jagged-check.txt "$OUT/jagged-check.txt"
