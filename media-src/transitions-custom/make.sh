set -euo pipefail
cd "$WORK"

# --- helpers -------------------------------------------------------------------------------------------------------
# Every log the page shows is made by one of these. A command that was meant to succeed must exit 0 and print something;
# a refusal must exit with the status the page says and print something. Any other result stops the build.
# The build ran in a scratch directory, and dalcy prints absolute paths. $WORK is replaced by "." in every log.
tidy() { # file
  [ -s "$1" ] || { echo "$1 is empty" >&2; return 1; }
  sed -i "s|$WORK|.|g" "$1"
  if grep -q "/home/" "$1"; then echo "$1 still holds a home path" >&2; return 1; fi
}
ok() { # log, then the command's arguments; the log holds stdout only
  local log=$1 rc=0
  shift
  run "$@" > "$log" || rc=$?
  [ "$rc" -eq 0 ] || { echo "dalcy $* exited $rc, want 0" >&2; return 1; }
  tidy "$log"
}
refuse() { # log, status, then the command's arguments; the log holds stdout and stderr
  local log=$1 want=$2 rc=0
  shift 2
  run "$@" > "$log" 2>&1 || rc=$?
  [ "$rc" -eq "$want" ] || { echo "dalcy $* exited $rc, want $want" >&2; return 1; }
  tidy "$log"
}

# --- fixtures made by ffmpeg, for the measurements -----------------------------------------------------------------
# Two 64x48 clips of one grey each, lossless h264 (crf 0) in 4:2:0. Their luma is read back below.
solid() { # file colour
  ffmpeg -hide_banner -loglevel error -y -f lavfi -i "color=c=$2:s=64x48:r=24:d=2" -c:v libx264 -crf 0 -pix_fmt yuv420p "$1"
  [ -s "$1" ]
}
solid solid-a.mp4 0x606060
solid solid-b.mp4 0xc0c0c0

# One plane of one frame of a video, as raw 8-bit bytes: plane (y, u or v), frame number (from 0).
rawplane() { # video plane frame
  ffmpeg -hide_banner -loglevel error -i "$1" -vf "select=eq(n\,$3),extractplanes=$2" -frames:v 1 -f rawvideo -pix_fmt gray -
}
# plane video plane frame width height row columns: min, max and the listed values of one row, from rawplane
plane() {
  local line
  line=$(rawplane "$1" "$2" "$3" | python3 -I "$WORK/plane.py" "$4" "$5" "$6" "$7")
  [ -n "$line" ] || { echo "no plane line for $1 $2 $3" >&2; return 1; }
  printf '%s frame %s: %s\n' "$2" "$3" "$line"
}

# A project of two 64x48 solid clips, 1 s each, the second joined by a 5-frame transition (flow-mapping text given).
# The first blend frame is frame 19 and the last is frame 23.
msolid() { # file transition-text
  printf 'version: 1\n\noutput:\n  file: %s.mp4\n  size: 64x48\n  fps: 24\n  video: {codec: h264, crf: 0, preset: ultrafast}\n' "${1%.dalcy.yaml}"
  printf '\nmedia:\n  a: solid-a.mp4\n  b: solid-b.mp4\n\ntracks:\n  - name: main\n    kind: video\n    clips:\n'
  printf '      - {id: a, media: a, in: 0s, out: 1s}\n      - id: b\n        media: b\n        in: 0s\n        out: 1s\n        transition: %s\n' "$2"
}
# render a measurement project and print its output file name
mrender() { # name expr
  msolid "$1.dalcy.yaml" "{kind: custom, length: 5f, expr: \"$2\"}" > "$1.dalcy.yaml"
  ok "$1-check.txt" check -p "$1.dalcy.yaml"
  ok "$1-render.txt" render -p "$1.dalcy.yaml"
  [ -s "$1.mp4" ] || { echo "no $1.mp4" >&2; return 1; }
  cp "$1.dalcy.yaml" "$1-check.txt" "$OUT/"
}

# --- the sources of the measurements ---------------------------------------------------------------------------------
{
  echo "source A (0x606060), luma:"; plane solid-a.mp4 y 0 64 48 0 0,63
  echo "source B (0xc0c0c0), luma:"; plane solid-b.mp4 y 0 64 48 0 0,63
  echo "source A, u:"; plane solid-a.mp4 u 0 32 24 0 0,31
} > "$OUT/sources.txt"
[ -s "$OUT/sources.txt" ]

# --- P: its direction, measured on a luma of P*200+20 -------------------------------------------------------------
mrender m-direction 'P*200+20'
ffprobe -v error -select_streams v:0 -show_entries stream=pix_fmt,nb_frames -of csv=p=0 m-direction.mp4 > m-direction-probe.txt
[ "$(cat m-direction-probe.txt)" = "yuv420p,43" ] || { echo "m-direction.mp4 is not yuv420p with 43 frames: $(cat m-direction-probe.txt)" >&2; exit 1; }
{
  for n in 18 19 20 21 22 23 24; do plane m-direction.mp4 y $n 64 48 0 0,63; done
} > "$OUT/direction.txt"
[ "$(wc -l < "$OUT/direction.txt")" -eq 7 ]
cp m-direction-probe.txt "$OUT/direction-probe.txt"

# --- the clamp to 0..255 ---------------------------------------------------------------------------------------------
# luma times 3 (the formula leaves the colour planes alone), and luma of A minus luma of B
mrender m-high 'if(eq(PLANE,0),A*3,A)'
mrender m-low 'A-B'
{
  echo "if(eq(PLANE,0),A*3,A)"; for n in 18 19 21 23 24; do plane m-high.mp4 y $n 64 48 0 0,63; done
  echo "A-B";                   for n in 18 19 21 23 24; do plane m-low.mp4 y $n 64 48 0 0,63; done
} > "$OUT/clamp.txt"
[ "$(wc -l < "$OUT/clamp.txt")" -eq 12 ]

# --- X, Y, W, H and PLANE in the luma and colour planes -----------------------------------------------------------
mrender m-x 'X'
mrender m-w 'W'
mrender m-h 'H'
mrender m-y 'Y'
mrender m-plane 'PLANE*50'
mrender m-xw 'X/W*255'
mrender m-yh 'Y/H*255'
{
  echo "X";
  plane m-x.mp4 y 21 64 48 0 0,1,2,3,62,63
  plane m-x.mp4 u 21 32 24 0 0,1,2,3,30,31
  echo "Y";
  plane m-y.mp4 y 21 64 48 5 0
  plane m-y.mp4 u 21 32 24 5 0
  echo "W";
  plane m-w.mp4 y 21 64 48 0 0
  plane m-w.mp4 u 21 32 24 0 0
  echo "H";
  plane m-h.mp4 y 21 64 48 0 0
  plane m-h.mp4 u 21 32 24 0 0
  echo "PLANE*50";
  plane m-plane.mp4 y 21 64 48 0 0
  plane m-plane.mp4 u 21 32 24 0 0
  plane m-plane.mp4 v 21 32 24 0 0
  echo "X/W*255";
  plane m-xw.mp4 y 21 64 48 0 0,16,32,48,63
  plane m-xw.mp4 u 21 32 24 0 0,8,16,24,31
  echo "Y/H*255, rows 0 12 24 36 47 (luma) and 0 6 12 18 23 (colour) in column 0";
  for r in 0 12 24 36 47; do plane m-yh.mp4 y 21 64 48 "$r" 0; done
  for r in 0 6 12 18 23; do plane m-yh.mp4 u 21 32 24 "$r" 0; done
} > "$OUT/planes.txt"
[ -s "$OUT/planes.txt" ]
cp m-x.dalcy.yaml "$OUT/m-x.dalcy.yaml"

# --- three formulas on footage, one still in the middle of each blend -------------------------------------------
# A blend of 12 frames starts at frame 60; the still at 2.75 s is frame 66, the sixth of the blend.
for name in reveal blinds circle; do
  ok "$name-check.txt" check -p "$name.dalcy.yaml"
  run still --at 2.75s -p "$name.dalcy.yaml" --json > "$name-still.json"
  [ "$(jq -r .frame "$name-still.json")" -eq 66 ] || { echo "$name: still is not frame 66" >&2; exit 1; }
  png=$(jq -r .output "$name-still.json")
  [ -s "$png" ] || { echo "$name: no still at $png" >&2; exit 1; }
  cp "$png" "$OUT/$name-2.75s.png"
  cp "$name.dalcy.yaml" "$name-check.txt" "$OUT/"
done
# the transition's line of the filter chain dalcy builds for the first, from dalcy graph (the log has the ffmpeg path of
# this machine in its first lines, so only the xfade line is kept)
run graph -p reveal.dalcy.yaml > reveal-graph.txt
grep -F 'xfade=transition=custom' reveal-graph.txt > reveal-xfade.txt || { echo "no xfade line in the graph" >&2; exit 1; }
tidy reveal-xfade.txt
cp reveal-xfade.txt "$OUT/reveal-xfade.txt"
grep -F 'acrossfade=' reveal-graph.txt > reveal-acrossfade.txt || { echo "no acrossfade line in the graph" >&2; exit 1; }
tidy reveal-acrossfade.txt
cp reveal-acrossfade.txt "$OUT/reveal-acrossfade.txt"

# --- refusals and the edge of each limit ------------------------------------------------------------------------------
# A project of two solid clips on one video track, the second with the transition given (flow-mapping text).
mkproj() { msolid "$1" "$2" > "$1"; }
# A project that puts the transition on a second video track.
mkupper() {
  {
    printf 'version: 1\n\noutput:\n  file: %s.mp4\n  size: 64x48\n  fps: 24\n  video: {codec: h264, crf: 0, preset: ultrafast}\n' "${1%.dalcy.yaml}"
    printf '\nmedia:\n  a: solid-a.mp4\n  b: solid-b.mp4\n\ntracks:\n  - name: main\n    kind: video\n    clips:\n      - {id: base, media: a, in: 0s, out: 2s}\n'
    printf '  - name: over\n    kind: video\n    clips:\n      - {id: a, media: a, in: 0s, out: 1s, at: 0s}\n      - id: b\n        media: b\n        in: 0s\n        out: 1s\n        transition: %s\n' "$2"
  } > "$1"
}
bal() { python3 -I -c 'import sys
def t(n): return "A" if n == 1 else "(" + t(n // 2) + "+" + t(n - n // 2) + ")"
print(t(int(sys.argv[1])))' "$1"; }
nest() { local e=A i; for i in $(seq 1 "$1"); do e="abs($e)"; done; printf '%s' "$e"; }
pad() { printf 'A%*s' "$1" ''; }   # A followed by spaces: a formula of 1+N characters

mkdir -p "$OUT/refusals"
refusal() { # name, expr  (an expr of custom kind, 5 frames)
  mkproj "$1.dalcy.yaml" "{kind: custom, length: 5f, expr: \"$2\"}"
  refuse "$1.txt" 1 check -p "$1.dalcy.yaml"
  cp "$1.dalcy.yaml" "$1.txt" "$OUT/refusals/"
}
accept() { # name, expr
  mkproj "$1.dalcy.yaml" "{kind: custom, length: 5f, expr: \"$2\"}"
  ok "$1.txt" check -p "$1.dalcy.yaml"
  cp "$1.dalcy.yaml" "$1.txt" "$OUT/refusals/"
}
mkproj r-missing.dalcy.yaml '{kind: custom, length: 5f}'
refuse r-missing.txt 1 check -p r-missing.dalcy.yaml
mkproj r-onkind.dalcy.yaml '{kind: dissolve, length: 5f, expr: "A"}'
refuse r-onkind.txt 1 check -p r-onkind.dalcy.yaml
mkupper r-upper.dalcy.yaml '{kind: custom, length: 5f, expr: "A"}'
refuse r-upper.txt 1 check -p r-upper.dalcy.yaml
cp r-missing.dalcy.yaml r-missing.txt r-onkind.dalcy.yaml r-onkind.txt r-upper.dalcy.yaml r-upper.txt "$OUT/refusals/"
refusal r-var 'A+Z'
refusal r-func 'sqrt(A)'
refusal r-clip 'clip(A,0,255)'
refusal r-args 'if(A,B)'
refusal r-div-p 'A/P'
refusal r-div-frac 'A/0.5'
refusal r-div-bracket 'A/(W)'
refusal r-exp 'A*1e3'
refusal r-big 'A*1000001'
refusal r-dot '.5*A'
refusal r-pct 'A%2'
refusal r-open '(A+B'
refusal r-call-open 'if(A,B,A'
refusal r-empty ''
refusal r-trail 'A B'
refusal r-len "$(pad 256)"
refusal r-nodes "$(bal 33)"
refusal r-depth "$(nest 8)"
accept a-div-w 'A/W'
accept a-div-h 'A/H'
accept a-div-1 'A/1'
accept a-div-2 'A/2'
accept a-big 'A*1000000'
accept a-len "$(pad 255)"
accept a-nodes "$(bal 32)"
accept a-depth "$(nest 7)"

# a render of a refused project: the same message, and no output file
rm -f r-var.mp4
refuse r-var-render.txt 1 render -p r-var.dalcy.yaml
[ ! -e r-var.mp4 ] || { echo "r-var.mp4 exists after a refused render" >&2; exit 1; }
cp r-var-render.txt "$OUT/refusals/"
