set -euo pipefail
cd "$WORK"
mkdir -p src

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
  cp "$log" "$OUT/$log"
}
refuse() { # log, status, then the command's arguments; the log holds stdout and stderr
  local log=$1 want=$2 rc=0
  shift 2
  run "$@" > "$log" 2>&1 || rc=$?
  [ "$rc" -eq "$want" ] || { echo "dalcy $* exited $rc, want $want" >&2; cat "$log" >&2; return 1; }
  tidy "$log"
  cp "$log" "$OUT/$log"
}
num() { [[ $1 =~ ^-?[0-9]+(\.[0-9]+)?$ ]] || { echo "not a number: '$1'" >&2; return 1; }; }
# framecount file: the number of frames of the first video stream, counted by decoding them
framecount() {
  local v
  v=$(ffprobe -v error -count_frames -select_streams v:0 -show_entries stream=nb_read_frames -of csv=p=0 "$1") \
    || { echo "ffprobe failed on $1" >&2; return 1; }
  [[ $v =~ ^[0-9]+$ ]] || { echo "no frame count for $1: '$v'" >&2; return 1; }
  printf '%s' "$v"
}
# want_frames file n: stops the build unless the file has n frames. Call it as a statement of its own.
want_frames() {
  local v
  v=$(framecount "$1") || return 1
  [ "$v" -eq "$2" ] || { echo "$1 has $v frames, want $2" >&2; return 1; }
}
# md5s file first-frame last-frame: one md5 per decoded picture, in order, by its number in the file
md5s() {
  local v h
  # Bash clears set -e inside a command substitution, so the status is tested here; pipefail passes ffmpeg's status on.
  v=$(ffmpeg -v error -i "$1" -map 0:v -vf "select=between(n\,$2\,$3)" -fps_mode passthrough -f framemd5 - \
    | awk -F, '!/^#/{gsub(/ /,"",$NF); print $NF}') || { echo "ffmpeg or awk failed on $1 $2-$3" >&2; return 1; }
  [ "$(printf '%s\n' "$v" | wc -l)" -eq $(( $3 - $2 + 1 )) ] || { echo "wrong md5 count for $1 $2-$3" >&2; return 1; }
  for h in $v; do [[ $h =~ ^[0-9a-f]{32}$ ]] || { echo "bad md5 '$h' for $1 $2-$3" >&2; return 1; }; done
  printf '%s\n' "$v"
}
# frame file n out: one decoded picture as a png
frame() {
  ffmpeg -hide_banner -loglevel error -y -i "$1" -map 0:v -vf "select=eq(n\,$2)" -fps_mode passthrough -frames:v 1 "$3"
  [ -s "$3" ]
}
# project file name media inS outS speed-lines size: a one-clip project, the clip smooth when $9 is "smooth"
proj() { # file media in out speed-line size smooth-line
  {
    printf 'version: 1\n\noutput:\n  file: %s.mp4\n  size: %s\n  fps: 24\n  video: {codec: h264, crf: 0, preset: ultrafast}\n' "${1%.dalcy.yaml}" "$6"
    printf '\nmedia:\n  src: %s\n\ntracks:\n  - name: main\n    kind: video\n    clips:\n' "$2"
    printf '      - id: clip\n        media: src\n        in: %s\n        out: %s\n%s%s' "$3" "$4" "$5" "$7"
  } > "$1"
  grep -q '^version: 1$' "$1"
}
SM=$'        smooth: true\n'

# --- the sources, made by ffmpeg from the Tears of Steel clips ------------------------------------------------------------
# walk.mp4: 4 s of thom.mp4 from 1 s, 640x266, no sound. cut.mp4: 1 s of thom.mp4 and then 1 s of ship.mp4, a hard cut at
# frame 24 (the second shot's first frame), same size and encoding.
ENC="-c:v libx264 -crf 18 -g 24 -pix_fmt yuv420p"
ffmpeg -hide_banner -loglevel error -y -i media/thom.mp4 -ss 1 -t 4 -an -vf scale=640:266,setsar=1 $ENC src/walk.mp4
ffmpeg -hide_banner -loglevel error -y -i media/thom.mp4 -ss 1 -t 1 -an -vf scale=640:266,setsar=1 $ENC src/shot1.mp4
ffmpeg -hide_banner -loglevel error -y -i media/ship.mp4 -ss 1 -t 1 -an -vf scale=640:266,setsar=1 $ENC src/shot2.mp4
ffmpeg -hide_banner -loglevel error -y -i src/shot1.mp4 -i src/shot2.mp4 -filter_complex "[0:v][1:v]concat=n=2:v=1:a=0" $ENC src/cut.mp4
for f in src/walk.mp4 src/cut.mp4; do [ -s "$f" ] || { echo "no $f" >&2; exit 1; }; done
want_frames src/walk.mp4 96
want_frames src/cut.mp4 48

# --- slow motion with and without smooth ---------------------------------------------------------------------------------
# One second of walk.mp4 (source frames 24 to 47) at speed 0.25: 96 output frames, 4 for each source frame.
proj plain.dalcy.yaml src/walk.mp4 1s 2s $'        speed: 0.25\n' 640x266 ""
proj smooth.dalcy.yaml src/walk.mp4 1s 2s $'        speed: 0.25\n' 640x266 "$SM"
grep -q 'smooth: true' smooth.dalcy.yaml
if grep -q 'smooth' plain.dalcy.yaml; then echo "plain.dalcy.yaml mentions smooth" >&2; exit 1; fi
cp plain.dalcy.yaml smooth.dalcy.yaml "$OUT/"
ok check-plain.txt check -p plain.dalcy.yaml
ok check-smooth.txt check -p smooth.dalcy.yaml
ok render-plain.txt render -p plain.dalcy.yaml
ok render-smooth.txt render -p smooth.dalcy.yaml
cp .dalcy/graph.txt graph-smooth.txt
# the graph is of the render that ran last: the smooth one
grep -q minterpolate graph-smooth.txt
tidy graph-smooth.txt
sed 's/;$//' graph-smooth.txt | head -1 > "$OUT/graph-smooth.txt"
want_frames plain.mp4 96
want_frames smooth.mp4 96
# distinct pictures among the first 12 output frames, by md5 of the decoded picture (the outputs are lossless h264)
md5s plain.mp4 0 11 > plain.md5
md5s smooth.mp4 0 11 > smooth.md5
dp=$(sort -u plain.md5 | wc -l); ds=$(sort -u smooth.md5 | wc -l)
num "$dp"; num "$ds"
{
  printf 'output frames 0 to 11, distinct pictures (md5 of the decoded picture)\n'
  printf '%-22s%s\n' "without smooth" "$dp"
  printf '%-22s%s\n' "with smooth: true" "$ds"
} > distinct.txt
cp distinct.txt "$OUT/distinct.txt"
cat distinct.txt
# the comparison picture: output frame 2 (halfway between source frames 24 and 25 at speed 0.25 is frame 2) of each, and
# the absolute difference of it from output frame 0, brightened 8 times
for f in plain smooth; do
  frame $f.mp4 0 $f-0.png; frame $f.mp4 2 $f-2.png
  ffmpeg -hide_banner -loglevel error -y -i $f-0.png -i $f-2.png \
    -filter_complex "[0:v][1:v]blend=all_mode=difference,format=gray,lut=y=clip(val*8\,0\,255),format=rgb24" $f-diff.png
  ffmpeg -hide_banner -loglevel error -y -i $f-2.png -i $f-diff.png -filter_complex "[0:v][1:v]hstack" $f-row.png
  [ -s $f-row.png ]
done
# the smooth picture, then the plain one, one above the other
ffmpeg -hide_banner -loglevel error -y -i smooth-row.png -i plain-row.png -filter_complex "[0:v][1:v]vstack,scale=960:-2" -q:v 3 "$OUT/compare.jpg"
[ -s "$OUT/compare.jpg" ]
ffmpeg -hide_banner -loglevel error -y -i smooth-2.png -q:v 2 "$OUT/smooth-2.jpg"
[ -s "$OUT/smooth-2.jpg" ]
# the picture of the features card, 960x400
ffmpeg -hide_banner -loglevel error -y -i smooth-2.png -vf scale=960:400 -q:v 3 "$OUT/card.jpg"
[ -s "$OUT/card.jpg" ]

# --- scene detection ----------------------------------------------------------------------------------------------------------------
# cut.mp4 has a hard cut between its frames 23 and 24. The clip plays source frames 12 to 35 at speed 0.5, 48 output
# frames: output frame 22 is source frame 23, output frame 24 is source frame 24, and output frame 23 is made from the two.
proj cut.dalcy.yaml src/cut.mp4 0.5s 1.5s $'        speed: 0.5\n' 640x266 "$SM"
cp cut.dalcy.yaml "$OUT/"
ok check-cut.txt check -p cut.dalcy.yaml
ok render-cut.txt render -p cut.dalcy.yaml
cp .dalcy/graph.txt graph-cut.txt
grep -q 'scd=fdiff:scd_threshold=10' graph-cut.txt
# The same first chain of that graph, with only the scene detection switched off, run by ffmpeg itself.
G=$(head -1 graph-cut.txt | sed 's/;$//' | sed 's/scd=fdiff:scd_threshold=10/scd=none/')
[ "$(printf '%s' "$G" | grep -c 'scd=none')" -eq 1 ]
printf '%s\n' "$G" > "$OUT/graph-cut-scd-none.txt"
ffmpeg -hide_banner -loglevel error -y -i src/cut.mp4 -filter_complex "$G" -map '[v0_0]' -c:v libx264 -crf 0 -preset ultrafast cut-none.mp4
want_frames cut.mp4 48
want_frames cut-none.mp4 48
md5s cut.mp4 22 24 > cut-on.md5; md5s cut-none.mp4 22 24 > cut-off.md5
same() { [ "$(sed -n "$2p" "$1")" = "$(sed -n "$3p" "$1")" ] && echo yes || echo no; }
{
  printf "%-62s%s\n" "by dalcy, scene detection on: frame 23 is frame 22" "$(same cut-on.md5 1 2)"
  printf "%-62s%s\n" "by dalcy, scene detection on: frame 23 is frame 24" "$(same cut-on.md5 2 3)"
  printf "%-62s%s\n" "by ffmpeg, scd=none: frame 23 is frame 22" "$(same cut-off.md5 1 2)"
  printf "%-62s%s\n" "by ffmpeg, scd=none: frame 23 is frame 24" "$(same cut-off.md5 2 3)"
  printf "%-62s%s\n" "the two runs: frame 22 is the same picture" "$([ "$(sed -n 1p cut-on.md5)" = "$(sed -n 1p cut-off.md5)" ] && echo yes || echo no)"
  printf "%-62s%s\n" "the two runs: frame 24 is the same picture" "$([ "$(sed -n 3p cut-on.md5)" = "$(sed -n 3p cut-off.md5)" ] && echo yes || echo no)"
} > cut-measures.txt
[ "$(wc -l < cut-measures.txt)" -eq 6 ]
cp cut-measures.txt "$OUT/"
cat cut-measures.txt
# output frames 22, 23, 24: dalcy's render above, the scd=none run below, each 320 px wide
for f in cut cut-none; do
  for k in 22 23 24; do frame $f.mp4 $k $f-$k.png; done
  ffmpeg -hide_banner -loglevel error -y -i $f-22.png -i $f-23.png -i $f-24.png -filter_complex "[0:v][1:v][2:v]hstack=3,scale=960:-2" $f-row.png
  [ -s $f-row.png ]
done
ffmpeg -hide_banner -loglevel error -y -i cut-row.png -i cut-none-row.png -filter_complex "vstack" -q:v 3 "$OUT/cut-compare.jpg"
[ -s "$OUT/cut-compare.jpg" ]

# --- preconditions: one refusal each ------------------------------------------------------------------------------------------
# Each project is the smooth project above (one second of walk.mp4 at speed 0.25) with one change.
bad() { # name, expected text, then proj arguments after the file: media in out speed-line size
  local name=$1 want=$2
  shift 2
  proj "bad-$name.dalcy.yaml" "$1" "$2" "$3" "$4" "$5" "$SM"
  cp "bad-$name.dalcy.yaml" "$OUT/"
  refuse "refuse-$name.txt" 1 check -p "bad-$name.dalcy.yaml"
  grep -q "$want" "refuse-$name.txt" || { echo "refuse-$name.txt lacks '$want'" >&2; cat "refuse-$name.txt" >&2; return 1; }
}
bad fast "needs a \`speed\` below 1" src/walk.mp4 1s 2s $'        speed: 1.5\n' 640x266
bad slow "needs a \`speed\` of at least 0.25" src/walk.mp4 1s 2s $'        speed: 0.2\n' 640x266
bad step "at most 2 decimal places" src/walk.mp4 1s 2s $'        speed: 0.333\n' 640x266
bad keyed "needs one constant" src/walk.mp4 0s 2s $'        speed:\n          - {at: 0f, value: 0.5}\n          - {at: 24f, value: 0.25}\n' 640x266
bad seek "does not work with \`seek\`" src/walk.mp4 1s 2s $'        speed: 0.25\n        seek: true\n' 640x266
# the fitted size: 640x266 fitted to a 64x48 output is 64x26
bad fit "pixels on each side" src/walk.mp4 1s 2s $'        speed: 0.25\n' 64x48
# A 10-bit file.
ffmpeg -hide_banner -loglevel error -y -i src/walk.mp4 -c:v libx264 -crf 18 -pix_fmt yuv420p10le src/tenbit.mp4
bad tenbit "8-bit planar" src/tenbit.mp4 1s 2s $'        speed: 0.25\n' 640x266
# A clip of 1824 output frames: 19 s of a 160x66 test video at speed 0.25.
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "testsrc2=s=160x66:r=24:d=19" -c:v libx264 -crf 30 -pix_fmt yuv420p src/long.mp4
bad length "at most 1800 output frames" src/long.mp4 0s 19s $'        speed: 0.25\n' 160x66
# A file of 3700 frames: 154.17 s of a 64x48 test video.
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "testsrc2=s=64x48:r=24:d=154.2" -c:v libx264 -crf 35 -preset ultrafast -pix_fmt yuv420p src/scan.mp4
bad scan "at most 3600 frames" src/scan.mp4 0s 1s $'        speed: 0.5\n' 64x48

# --- the smallest fitted picture -----------------------------------------------------------------------------------------------------
# A square source fitted to a square output: 32x32 is taken, 30x30 is refused.
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "testsrc2=s=64x64:r=24:d=2" -c:v libx264 -crf 18 -pix_fmt yuv420p src/square.mp4
proj fit32.dalcy.yaml src/square.mp4 0s 1s $'        speed: 0.5\n' 32x32 "$SM"
proj fit30.dalcy.yaml src/square.mp4 0s 1s $'        speed: 0.5\n' 30x30 "$SM"
cp fit32.dalcy.yaml fit30.dalcy.yaml "$OUT/"
ok check-fit32.txt check -p fit32.dalcy.yaml
ok render-fit32.txt render -p fit32.dalcy.yaml
want_frames fit32.mp4 48
refuse refuse-fit30.txt 1 check -p fit30.dalcy.yaml
grep -q 'fits to 30x30' refuse-fit30.txt

# --- a change of the picture inside the file ------------------------------------------------------------------------------------
# chg name jq-expression a-vf a-flags b-vf b-flags: a 4 s file made of walk.mp4 (source frames 0 to 95 at 24 fps). Its first
# 2 s are encoded with the a settings and its last 2 s, source frames 48 to 95, with the b settings, joined without
# re-encoding. ffprobe is asked for the member in every decoded frame, and the build stops unless the member is one value in
# frames 0 to 47 and another one in frames 48 to 95.
BASE="-c:v libx264 -crf 24 -g 24"
seg() { # out start vf flags
  ffmpeg -hide_banner -loglevel error -y -i src/walk.mp4 -ss "$2" -t 2 -an -vf "$3" $BASE $4 "$1"
  [ -s "$1" ]
}
: > members.txt
chg() {
  local name=$1 expr=$2
  seg "src/$name-a.mp4" 0 "$3" "$4"
  seg "src/$name-b.mp4" 2 "$5" "$6"
  printf "file '%s'\nfile '%s'\n" "$WORK/src/$name-a.mp4" "$WORK/src/$name-b.mp4" > "src/$name.txt"
  ffmpeg -hide_banner -loglevel error -y -f concat -safe 0 -i "src/$name.txt" -c copy "src/chg-$name.mp4"
  want_frames "src/chg-$name.mp4" 96
  ffprobe -v error -select_streams v:0 -show_frames -of json "src/chg-$name.mp4" > "chg-$name.json"
  local a b
  a=$(jq -r ".frames[47] | $expr" "chg-$name.json"); b=$(jq -r ".frames[48] | $expr" "chg-$name.json")
  [ -n "$a" ] && [ "$a" != null ] && [ -n "$b" ] && [ "$b" != null ] && [ "$a" != "$b" ] \
    || { echo "$name: '$a' at frame 47 and '$b' at frame 48" >&2; return 1; }
  [ "$(jq -r "[.frames[:48][] | $expr] | unique | length" "chg-$name.json")" -eq 1 ]
  [ "$(jq -r "[.frames[48:][] | $expr] | unique | length" "chg-$name.json")" -eq 1 ]
  printf '%-20s %-18s %s\n' "$name" "frames 0-47: $a" "frames 48-95: $b" >> members.txt
  # a clip of source frames 24 to 71 (it spans the change), at speed 0.5
  proj "chg-$name.dalcy.yaml" "src/chg-$name.mp4" 1s 3s $'        speed: 0.5\n' 640x266 "$SM"
  cp "chg-$name.dalcy.yaml" "$OUT/"
  refuse "refuse-chg-$name.txt" 1 check -p "chg-$name.dalcy.yaml"
  grep -q "from frame 48" "refuse-chg-$name.txt" || { cat "refuse-chg-$name.txt" >&2; return 1; }
}
S1="scale=640:266,setsar=1"
chg size '"\(.width)x\(.height)"' "$S1" "" "scale=320:134,setsar=1" ""
chg pixfmt .pix_fmt "$S1" "-pix_fmt yuv420p" "$S1" "-pix_fmt yuv444p"
chg matrix .color_space "$S1" "-colorspace bt709" "$S1" "-colorspace smpte170m"
chg range .color_range "$S1" "-color_range tv" "$S1" "-color_range pc"
chg chroma .chroma_location "$S1" "-chroma_sample_location left" "$S1" "-chroma_sample_location topleft"
# Two members the guide refuses as a precaution and did not measure. These runs show the refusal only, not any lost frame.
chg primaries .color_primaries "$S1,setparams=color_primaries=bt709" "" "$S1,setparams=color_primaries=bt2020" ""
chg transfer .color_transfer "$S1,setparams=color_trc=bt709" "" "$S1,setparams=color_trc=smpte2084" ""
cp members.txt "$OUT/members.txt"
cat members.txt

# --- where the change falls: the size change, at frame 48, against the end of the clip ------------------------------------------
# The change is "before 2 frames past the clip's end" when frame 48 is before frame out+2. At speed 0.5:
#   out 46f: 48 is not before 48, the clip is taken and renders 92 frames.   out 47f: 48 is before 49, refused.
#   a clip that starts at the change (in 2s, frame 48): refused.   a clip that ends at frame 24 (1 s): taken.
chgproj() { # name in out
  proj "$1.dalcy.yaml" src/chg-size.mp4 "$2" "$3" $'        speed: 0.5\n' 640x266 "$SM"
  cp "$1.dalcy.yaml" "$OUT/"
}
chgproj at46 0s 46f
chgproj at47 0s 47f
chgproj from48 2s 3s
chgproj end24 0s 1s
ok check-at46.txt check -p at46.dalcy.yaml
ok render-at46.txt render -p at46.dalcy.yaml
refuse refuse-at47.txt 1 check -p at47.dalcy.yaml
refuse refuse-from48.txt 1 check -p from48.dalcy.yaml
ok check-end24.txt check -p end24.dalcy.yaml
ok render-end24.txt render -p end24.dalcy.yaml
grep -q 'from frame 48' refuse-at47.txt
grep -q 'from frame 48' refuse-from48.txt
a46=$(framecount at46.mp4); a24=$(framecount end24.mp4)
w46=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 at46.mp4)
num "$a46"; num "$a24"
[ -n "$w46" ]
# A clip that is not smooth and spans the change, rendered by dalcy: source frames 24 to 71 at speed 1, 48 frames wanted.
proj plainspan.dalcy.yaml src/chg-size.mp4 1s 3s "" 640x266 ""
cp plainspan.dalcy.yaml "$OUT/"
ok check-plainspan.txt check -p plainspan.dalcy.yaml
rc=0; run render -p plainspan.dalcy.yaml > render-plainspan.txt 2>&1 || rc=$?
[ "$rc" -eq 3 ] || { echo "plain render exited $rc, want 3" >&2; exit 1; }
tidy render-plainspan.txt
cp render-plainspan.txt "$OUT/"
ps=$(framecount plainspan.mp4); num "$ps"
{
  printf '%-76s%s\n' "smooth clip out 46f, speed 0.5: output frames (92 wanted)" "$a46"
  printf '%-76s%s\n' "smooth clip out 1s (frame 24), speed 0.5: output frames (48 wanted)" "$a24"
  printf '%-76s%s\n' "plain clip 1s to 3s across the change, speed 1: output frames (48 wanted)" "$ps"
} > boundary.txt
cp boundary.txt "$OUT/"
cat boundary.txt
