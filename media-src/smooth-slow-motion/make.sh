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
  grep -Eq ': ok: [0-9]+ clips|: [0-9]+ frames in ' "$log" || { echo "$log lacks the line of a good run" >&2; return 1; }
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
# --- parsers ----------------------------------------------------------------------------------------------------------
# Every value read from a tool goes through field. None of these helpers relies on set -e, which Bash ignores inside
# a condition and inside a command substitution: each tests its own statuses and returns 1. Call them as statements, or
# as x=$(helper ...) on a line of their own. Run the negative cases with SELFTEST=1 (see selftest below).
RE_INT='^[0-9]+$'
RE_MD5='^[0-9a-f]{32}$'
# field name value regex: prints the value when it is not empty and the whole of it matches the regex.
field() {
  [ -n "$2" ] || { echo "$1: empty" >&2; return 1; }
  [[ $2 =~ $3 ]] || { echo "$1: '$2' does not match $3" >&2; return 1; }
  printf '%s' "$2"
}
# count_lines name text n: fails unless the text has exactly n lines, none of them empty.
count_lines() {
  local got l
  [ -n "$2" ] || { echo "$1: empty" >&2; return 1; }
  got=$(printf '%s\n' "$2" | wc -l) || { echo "$1: wc failed" >&2; return 1; }
  [ "$got" -eq "$3" ] || { echo "$1: $got lines, want $3" >&2; return 1; }
  while IFS= read -r l; do [ -n "$l" ] || { echo "$1: an empty line" >&2; return 1; }; done <<< "$2"
}
# jqf name file expression regex: one value out of a json file; "null" is refused.
jqf() {
  local v
  v=$(jq -r "$3" "$2") || { echo "$1: jq failed on $2" >&2; return 1; }
  [ "$v" != null ] || { echo "$1: null" >&2; return 1; }
  field "$1" "$v" "$4"
}
# framecount file: the number of frames of the first video stream, counted by decoding them
framecount() {
  local v
  v=$(ffprobe -v error -count_frames -select_streams v:0 -show_entries stream=nb_read_frames -of csv=p=0 "$1") \
    || { echo "ffprobe failed on $1" >&2; return 1; }
  field "frame count of $1" "$v" "$RE_INT"
}
# want_frames file n: stops the build unless the file has n frames.
want_frames() {
  local v
  v=$(framecount "$1") || return 1
  [ "$v" -eq "$2" ] || { echo "$1 has $v frames, want $2" >&2; return 1; }
}
# want_size file WxH: stops the build unless the picture has that size.
want_size() {
  local v
  v=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 "$1") \
    || { echo "ffprobe failed on $1" >&2; return 1; }
  field "size of $1" "$v" '^[0-9]+x[0-9]+$' > /dev/null || return 1
  [ "$v" = "$2" ] || { echo "$1 is $v, want $2" >&2; return 1; }
}
# want_complete file: stops the build unless ffmpeg decodes the whole file without a message.
want_complete() {
  local err
  err=$(ffmpeg -v error -i "$1" -f null - 2>&1) || { echo "ffmpeg failed on $1: $err" >&2; return 1; }
  [ -z "$err" ] || { echo "$1 does not decode cleanly: $err" >&2; return 1; }
}
# want_image file WxH: the size, and a clean decode of the whole file.
want_image() {
  want_size "$1" "$2" || return 1
  want_complete "$1"
}
# occurrences text token: how many times the token is in the text. Plain Bash, no subprocess.
occurrences() {
  local rest=${1//"$2"/}
  echo $(( (${#1} - ${#rest}) / ${#2} ))
}
# swap_scd chain: prints the chain with the scene detection switched off. It fails unless the old setting is in the chain
# once, the new one is in the result once, and no other scd setting is left.
swap_scd() {
  local old='scd=fdiff:scd_threshold=10' new='scd=none' n out
  n=$(occurrences "$1" "$old")
  [ "$n" -eq 1 ] || { echo "the chain holds $n of '$old', want 1" >&2; return 1; }
  out=${1/"$old"/"$new"}
  n=$(occurrences "$out" "$new")
  [ "$n" -eq 1 ] || { echo "the new chain holds $n of '$new', want 1" >&2; return 1; }
  n=$(occurrences "$out" "scd=")
  [ "$n" -eq 1 ] || { echo "the new chain holds $n scd settings, want 1" >&2; return 1; }
  printf '%s' "$out"
}
# check_member name expression a b: reads chg-NAME.json. The array must hold 96 frames, every frame must give the member as a
# plain token, frames 0-47 must all be a and frames 48-95 all be b, and a row is written only then.
check_member() {
  local name=$1 expr=$2 j="chg-$1.json" re='^[A-Za-z0-9_.:,x-]+$' n a b
  n=$(jqf "$name: frames in the json" "$j" '.frames | length' "$RE_INT") || return 1
  [ "$n" -eq 96 ] || { echo "$name: $n frames in the json, want 96" >&2; return 1; }
  n=$(jqf "$name: frames 0-47 that are $3" "$j" "[.frames[:48][] | $expr | select(. == \"$3\")] | length" "$RE_INT") || return 1
  [ "$n" -eq 48 ] || { echo "$name: $n of frames 0-47 are '$3', want 48" >&2; return 1; }
  n=$(jqf "$name: frames 48-95 that are $4" "$j" "[.frames[48:][] | $expr | select(. == \"$4\")] | length" "$RE_INT") || return 1
  [ "$n" -eq 48 ] || { echo "$name: $n of frames 48-95 are '$4', want 48" >&2; return 1; }
  a=$(jqf "$name at frame 47" "$j" ".frames[47] | $expr" "$re") || return 1
  b=$(jqf "$name at frame 48" "$j" ".frames[48] | $expr" "$re") || return 1
  [ "$a" = "$3" ] && [ "$b" = "$4" ] || { echo "$name: '$a' and '$b' at frames 47 and 48, want '$3' and '$4'" >&2; return 1; }
  printf '%-20s %-18s %s\n' "$name" "frames 0-47: $a" "frames 48-95: $b" >> members.txt
}
# check_boundary a46 a24 ps log: the two accepted renders must decode to 92 and 48 frames. The deliberately short render must
# decode to a positive count below 48 that is the count the render's own frame_count line reports.
check_boundary() {
  local a46 a24 ps
  a46=$(field "frames of at46.mp4" "$1" "$RE_INT") || return 1
  a24=$(field "frames of end24.mp4" "$2" "$RE_INT") || return 1
  ps=$(field "frames of plainspan.mp4" "$3" "$RE_INT") || return 1
  [ "$a46" -eq 92 ] || { echo "at46.mp4 has $a46 frames, want 92" >&2; return 1; }
  [ "$a24" -eq 48 ] || { echo "end24.mp4 has $a24 frames, want 48" >&2; return 1; }
  [ "$ps" -ge 1 ] && [ "$ps" -lt 48 ] || { echo "plainspan.mp4 has $ps frames, want 1 to 47" >&2; return 1; }
  [[ $4 == *"error: $ps frames; the timeline has 48"* ]] || { echo "the render log does not say '$ps frames; the timeline has 48'" >&2; return 1; }
}
# md5s file first-frame last-frame: one md5 per decoded picture, in order, by its number in the file. Each framemd5 row
# must have exactly the six fields stream, dts, pts, duration, size and hash before the hash is taken from it.
RE_ROW='^[0-9]+,[[:space:]]*-?[0-9]+,[[:space:]]*-?[0-9]+,[[:space:]]*[0-9]+,[[:space:]]*[0-9]+,[[:space:]]*[0-9a-f]{32}$'
md5s() {
  local v h row out=''
  v=$(ffmpeg -v error -i "$1" -map 0:v -vf "select=between(n\,$2\,$3)" -fps_mode passthrough -f framemd5 - \
    | awk '!/^#/') || { echo "ffmpeg or awk failed on $1 $2-$3" >&2; return 1; }
  count_lines "md5 rows of $1 $2-$3" "$v" $(( $3 - $2 + 1 )) || return 1
  while IFS= read -r row; do
    [[ $row =~ $RE_ROW ]] || { echo "framemd5 row of $1 $2-$3 has the wrong shape: '$row'" >&2; return 1; }
    h=${row##*,}
    h=${h// /}
    field "md5 of $1 $2-$3" "$h" "$RE_MD5" > /dev/null || return 1
    out+="$h"$'\n'
  done <<< "$v"
  printf '%s' "$out"
}
# hash_at file n: line n of a file of md5s
hash_at() {
  local v
  v=$(sed -n "${2}p" "$1") || { echo "sed failed on $1" >&2; return 1; }
  field "line $2 of $1" "$v" "$RE_MD5"
}
# same file n file m: yes when line n of the first file and line m of the second are the same md5, otherwise no
same() {
  local x y
  x=$(hash_at "$1" "$2") || return 1
  y=$(hash_at "$3" "$4") || return 1
  if [ "$x" = "$y" ]; then echo yes; else echo no; fi
}
# distinct file: the number of different lines in a file of md5s
distinct() {
  local v
  v=$(sort -u "$1" | wc -l) || { echo "sort failed on $1" >&2; return 1; }
  field "distinct pictures in $1" "$v" '^[1-9][0-9]*$'
}
# --- self-test ----------------------------------------------------------------------------------------------------------
# SELFTEST=1 OUT_DIR=.tmp/selftest tools/render-media.sh smooth-slow-motion runs this and nothing else. It feeds each parser
# an empty, short, extra, missing or malformed field and a failing tool, and stops unless every one is refused. Positive controls
# show the same stand-ins are accepted when they are right. Without OUT_DIR the run would empty media/<page>/commands.txt.
SB=$WORK/selftest-bin
NEG=0; POS=0
neg() { # name command...: the command must fail
  local name=$1
  shift
  if ( "$@" ) > /dev/null 2>&1; then echo "selftest: '$name' was accepted" >&2; exit 1; fi
  NEG=$((NEG + 1))
}
pos() { # name command...: the command must succeed
  local name=$1
  shift
  local out
  out=$( ( "$@" ) 2>&1 ) || { echo "selftest: '$name' was refused: $out" >&2; exit 1; }
  POS=$((POS + 1))
}
stubbed() { # output status command...: run the command with ffprobe and ffmpeg replaced by stand-ins
  local out=$1 rc=$2
  shift 2
  ( export PATH="$SB:$PATH" STUB_OUT="$out" STUB_RC="$rc"; "$@" )
}
selftest() {
  local h=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa row hdr='#format: frame checksums\n'
  mkdir -p "$SB"
  printf '#!/bin/bash\nprintf "%%b" "${STUB_OUT-}"\nexit "${STUB_RC:-0}"\n' > "$SB/ffprobe"
  cp "$SB/ffprobe" "$SB/ffmpeg"
  chmod +x "$SB/ffprobe" "$SB/ffmpeg"
  row="0, 0, 0, 1, 10, $h\n"
  # field and count_lines
  pos "field good" field n 12 "$RE_INT"
  neg "field empty" field n "" "$RE_INT"
  neg "field short md5" field n "${h:1}" "$RE_MD5"
  neg "field extra md5" field n "${h}0" "$RE_MD5"
  neg "field two numbers" field n "1 2" "$RE_INT"
  pos "count_lines good" count_lines n $'a\nb' 2
  neg "count_lines short" count_lines n $'a\nb' 3
  neg "count_lines extra" count_lines n $'a\nb\nc' 2
  neg "count_lines blank line" count_lines n $'a\n\nb' 3
  neg "count_lines empty" count_lines n "" 1
  # framecount, want_frames
  pos "framecount good" stubbed "48\n" 0 framecount x.mp4
  neg "framecount blank" stubbed "" 0 framecount x.mp4
  neg "framecount text" stubbed "abc\n" 0 framecount x.mp4
  neg "framecount two lines" stubbed "48\n49\n" 0 framecount x.mp4
  neg "framecount exit 8" stubbed "48\n" 8 framecount x.mp4
  pos "want_frames good" stubbed "48\n" 0 want_frames x.mp4 48
  neg "want_frames wrong" stubbed "47\n" 0 want_frames x.mp4 48
  neg "want_frames blank" stubbed "" 0 want_frames x.mp4 48
  # want_size
  pos "want_size good" stubbed "640x266\n" 0 want_size x.jpg 640x266
  neg "want_size blank" stubbed "" 0 want_size x.jpg 640x266
  neg "want_size one side" stubbed "640x\n" 0 want_size x.jpg 640x266
  neg "want_size extra" stubbed "640x266x1\n" 0 want_size x.jpg 640x266
  neg "want_size wrong" stubbed "320x134\n" 0 want_size x.jpg 640x266
  neg "want_size exit 8" stubbed "640x266\n" 8 want_size x.jpg 640x266
  # md5s, three rows wanted
  pos "md5s good" stubbed "$hdr$row$row$row" 0 md5s x.mp4 0 2
  neg "md5s blank hash" stubbed "$hdr$row""0, 1, 1, 1, 10, \n$row" 0 md5s x.mp4 0 2
  neg "md5s blank first hash" stubbed "${hdr}0, 1, 1, 1, 10, \n$row$row" 0 md5s x.mp4 0 2
  neg "md5s short hash" stubbed "$hdr$row""0, 1, 1, 1, 10, ${h:1}\n$row" 0 md5s x.mp4 0 2
  neg "md5s upper-case hash" stubbed "$hdr$row""0, 1, 1, 1, 10, ${h^^}\n$row" 0 md5s x.mp4 0 2
  neg "md5s extra field" stubbed "$hdr$row$row""0, 2, 2, 1, 10, $h, junk\n" 0 md5s x.mp4 0 2
  neg "md5s extra row" stubbed "$hdr$row$row$row$row" 0 md5s x.mp4 0 2
  neg "md5s missing row" stubbed "$hdr$row$row" 0 md5s x.mp4 0 2
  neg "md5s no output" stubbed "" 0 md5s x.mp4 0 2
  neg "md5s exit 8" stubbed "$hdr$row$row$row" 8 md5s x.mp4 0 2
  # hash_at, same, distinct on files
  printf '%s\n\n%s\n' "$h" "$h" > selftest-blank.md5
  printf '%s\n%s\n' "$h" "${h:1}" > selftest-short.md5
  printf '%s\n%s\n' "$h" "$h" > selftest-good.md5
  pos "hash_at good" hash_at selftest-good.md5 2
  neg "hash_at blank line" hash_at selftest-blank.md5 2
  neg "hash_at short" hash_at selftest-short.md5 2
  neg "hash_at missing line" hash_at selftest-good.md5 3
  pos "same good" same selftest-good.md5 1 selftest-good.md5 2
  neg "same blank" same selftest-blank.md5 1 selftest-blank.md5 2
  : > selftest-empty.md5
  pos "distinct good" distinct selftest-good.md5
  neg "distinct empty file" distinct selftest-empty.md5
  # jqf
  printf '{"a":"yuv420p","n":2,"z":null,"e":""}\n' > selftest.json
  pos "jqf good" jqf n selftest.json .a '^[a-z0-9]+$'
  neg "jqf null" jqf n selftest.json .z '^.+$'
  neg "jqf missing key" jqf n selftest.json .nokey '^.+$'
  neg "jqf empty string" jqf n selftest.json .e '^.*$'
  neg "jqf shape" jqf n selftest.json .a '^[0-9]+$'
  neg "jqf bad json" jqf n selftest-good.md5 .a '^.+$'
  # the framemd5 row shape: an empty sixth field followed by a seventh that looks like a hash
  neg "md5s empty sixth field, hash-like seventh" stubbed "$hdr$row$row""0, 2, 2, 1, 10, , $h\n" 0 md5s x.mp4 0 2
  neg "md5s five fields" stubbed "$hdr$row$row""0, 2, 2, 1, $h\n" 0 md5s x.mp4 0 2
  # swap_scd and occurrences
  pos "swap_scd good" swap_scd 'a,scd=fdiff:scd_threshold=10,b'
  neg "swap_scd no setting" swap_scd 'a,b'
  neg "swap_scd empty" swap_scd ''
  neg "swap_scd twice" swap_scd 'scd=fdiff:scd_threshold=10,scd=fdiff:scd_threshold=10'
  neg "swap_scd another scd setting" swap_scd 'scd=fdiff:scd_threshold=10,scd=foo'
  [ "$(swap_scd 'a,scd=fdiff:scd_threshold=10,b')" = 'a,scd=none,b' ] || { echo "selftest: swap_scd result" >&2; exit 1; }
  # check_member on made-up json: 96 frames, 48 of a then 48 of b
  jq -n '{frames:([range(0;48)|{w:"a"}]+[range(0;48)|{w:"b"}])}' > chg-stgood.json
  jq -n '{frames:([range(0;48)|{w:"a"}]+[range(0;47)|{w:"b"}])}' > chg-stshort.json
  jq -n '{frames:([range(0;48)|{w:"a"}]+[range(0;49)|{w:"b"}])}' > chg-stlong.json
  jq -n '{frames:([range(0;47)|{w:"a"}]+[{w:"c"}]+[range(0;48)|{w:"b"}])}' > chg-stmixed.json
  jq -n '{frames:([range(0;48)|{w:"a"}]+[{}]+[range(0;47)|{w:"b"}])}' > chg-stmissing.json
  jq -n '{frames:([range(0;48)|{w:1}]+[range(0;48)|{w:2}])}' > chg-stnumber.json
  jq -n '{}' > chg-stnone.json
  pos "check_member good" check_member stgood .w a b
  neg "check_member 95 frames" check_member stshort .w a b
  neg "check_member 97 frames" check_member stlong .w a b
  neg "check_member one odd value" check_member stmixed .w a b
  neg "check_member one record without the member" check_member stmissing .w a b
  neg "check_member numbers" check_member stnumber .w 1 2
  neg "check_member no frames" check_member stnone .w a b
  neg "check_member wrong first value" check_member stgood .w x b
  neg "check_member wrong second value" check_member stgood .w a x
  # check_boundary
  local ok="./plainspan.mp4: error: 26 frames; the timeline has 48"
  pos "check_boundary good" check_boundary 92 48 26 "$ok"
  neg "check_boundary at46 zero" check_boundary 0 48 26 "$ok"
  neg "check_boundary at46 blank" check_boundary "" 48 26 "$ok"
  neg "check_boundary end24 wrong" check_boundary 92 47 26 "$ok"
  neg "check_boundary short render zero" check_boundary 92 48 0 "$ok"
  neg "check_boundary short render full" check_boundary 92 48 48 "$ok"
  neg "check_boundary log says another count" check_boundary 92 48 25 "$ok"
  neg "check_boundary empty log" check_boundary 92 48 26 ""
  # a complete image: a prefix of a real jpeg keeps its header and size but does not decode cleanly
  ffmpeg -v error -y -f lavfi -i testsrc2=s=640x480 -frames:v 1 selftest-ok.jpg
  head -c 3000 selftest-ok.jpg > selftest-prefix.jpg
  pos "want_image good" want_image selftest-ok.jpg 640x480
  pos "want_size reads the prefix's size" want_size selftest-prefix.jpg 640x480
  neg "want_image prefix" want_image selftest-prefix.jpg 640x480
  neg "want_image wrong size" want_image selftest-ok.jpg 320x240
  echo "selftest ok: $NEG negative cases refused, $POS positive controls accepted"
}
if [ "${SELFTEST:-}" = 1 ]; then selftest; exit 0; fi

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
g1=$(head -1 graph-smooth.txt) || { echo "no graph line" >&2; exit 1; }
g1=${g1%;}
field "smooth graph line" "$g1" 'minterpolate=.*:scd=fdiff:scd_threshold=10' > /dev/null
printf '%s\n' "$g1" > "$OUT/graph-smooth.txt"
want_frames plain.mp4 96
want_frames smooth.mp4 96
# distinct pictures among the first 12 output frames, by md5 of the decoded picture (the outputs are lossless h264)
md5s plain.mp4 0 11 > plain.md5
md5s smooth.mp4 0 11 > smooth.md5
dp=$(distinct plain.md5)
ds=$(distinct smooth.md5)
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
want_image "$OUT/compare.jpg" 960x400
ffmpeg -hide_banner -loglevel error -y -i smooth-2.png -q:v 2 "$OUT/smooth-2.jpg"
want_image "$OUT/smooth-2.jpg" 640x266
# the picture of the features card, 960x400
ffmpeg -hide_banner -loglevel error -y -i smooth-2.png -vf scale=960:400 -q:v 3 "$OUT/card.jpg"
want_image "$OUT/card.jpg" 960x400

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
G0=$(head -1 graph-cut.txt) || { echo "no graph line" >&2; exit 1; }
G0=${G0%;}
G=$(swap_scd "$G0")
printf '%s\n' "$G" > "$OUT/graph-cut-scd-none.txt"
ffmpeg -hide_banner -loglevel error -y -i src/cut.mp4 -filter_complex "$G" -map '[v0_0]' -c:v libx264 -crf 0 -preset ultrafast cut-none.mp4
want_frames cut.mp4 48
want_frames cut-none.mp4 48
md5s cut.mp4 22 24 > cut-on.md5; md5s cut-none.mp4 22 24 > cut-off.md5
m1=$(same cut-on.md5 1 cut-on.md5 2); m2=$(same cut-on.md5 2 cut-on.md5 3)
m3=$(same cut-off.md5 1 cut-off.md5 2); m4=$(same cut-off.md5 2 cut-off.md5 3)
m5=$(same cut-on.md5 1 cut-off.md5 1); m6=$(same cut-on.md5 3 cut-off.md5 3)
{
  printf "%-62s%s\n" "by dalcy, scene detection on: frame 23 is frame 22" "$m1"
  printf "%-62s%s\n" "by dalcy, scene detection on: frame 23 is frame 24" "$m2"
  printf "%-62s%s\n" "by ffmpeg, scd=none: frame 23 is frame 22" "$m3"
  printf "%-62s%s\n" "by ffmpeg, scd=none: frame 23 is frame 24" "$m4"
  printf "%-62s%s\n" "the two runs: frame 22 is the same picture" "$m5"
  printf "%-62s%s\n" "the two runs: frame 24 is the same picture" "$m6"
} > cut-measures.txt
cp cut-measures.txt "$OUT/"
cat cut-measures.txt
# output frames 22, 23, 24: dalcy's render above, the scd=none run below, each 320 px wide
for f in cut cut-none; do
  for k in 22 23 24; do frame $f.mp4 $k $f-$k.png; done
  ffmpeg -hide_banner -loglevel error -y -i $f-22.png -i $f-23.png -i $f-24.png -filter_complex "[0:v][1:v][2:v]hstack=3,scale=960:-2" $f-row.png
  [ -s $f-row.png ]
done
ffmpeg -hide_banner -loglevel error -y -i cut-row.png -i cut-none-row.png -filter_complex "vstack" -q:v 3 "$OUT/cut-compare.jpg"
want_image "$OUT/cut-compare.jpg" 960x268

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
  check_member "$name" "$expr" "$7" "$8" || return 1
  # a clip of source frames 24 to 71 (it spans the change), at speed 0.5
  proj "chg-$name.dalcy.yaml" "src/chg-$name.mp4" 1s 3s $'        speed: 0.5\n' 640x266 "$SM"
  cp "chg-$name.dalcy.yaml" "$OUT/"
  refuse "refuse-chg-$name.txt" 1 check -p "chg-$name.dalcy.yaml"
  grep -q "from frame 48" "refuse-chg-$name.txt" || { cat "refuse-chg-$name.txt" >&2; return 1; }
}
S1="scale=640:266,setsar=1"
chg size '"\(.width)x\(.height)"' "$S1" "" "scale=320:134,setsar=1" "" 640x266 320x134
chg pixfmt .pix_fmt "$S1" "-pix_fmt yuv420p" "$S1" "-pix_fmt yuv444p" yuv420p yuv444p
chg matrix .color_space "$S1" "-colorspace bt709" "$S1" "-colorspace smpte170m" bt709 smpte170m
chg range .color_range "$S1" "-color_range tv" "$S1" "-color_range pc" tv pc
chg chroma .chroma_location "$S1" "-chroma_sample_location left" "$S1" "-chroma_sample_location topleft" left topleft
# Two members the guide refuses as a precaution and did not measure. These runs show the refusal only, not any lost frame.
chg primaries .color_primaries "$S1,setparams=color_primaries=bt709" "" "$S1,setparams=color_primaries=bt2020" "" bt709 bt2020
chg transfer .color_transfer "$S1,setparams=color_trc=bt709" "" "$S1,setparams=color_trc=smpte2084" "" bt709 smpte2084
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
a46=$(framecount at46.mp4)
a24=$(framecount end24.mp4)
want_size at46.mp4 640x266
# A clip that is not smooth and spans the change, rendered by dalcy: source frames 24 to 71 at speed 1, 48 frames wanted.
proj plainspan.dalcy.yaml src/chg-size.mp4 1s 3s "" 640x266 ""
cp plainspan.dalcy.yaml "$OUT/"
ok check-plainspan.txt check -p plainspan.dalcy.yaml
rc=0; run render -p plainspan.dalcy.yaml > render-plainspan.txt 2>&1 || rc=$?
[ "$rc" -eq 3 ] || { echo "plain render exited $rc, want 3" >&2; exit 1; }
tidy render-plainspan.txt
cp render-plainspan.txt "$OUT/"
ps=$(framecount plainspan.mp4)
plog=$(cat render-plainspan.txt) || { echo "cannot read render-plainspan.txt" >&2; exit 1; }
check_boundary "$a46" "$a24" "$ps" "$plog"
{
  printf '%-76s%s\n' "smooth clip out 46f, speed 0.5: output frames (92 wanted)" "$a46"
  printf '%-76s%s\n' "smooth clip out 1s (frame 24), speed 0.5: output frames (48 wanted)" "$a24"
  printf '%-76s%s\n' "plain clip 1s to 3s across the change, speed 1: output frames (48 wanted)" "$ps"
} > boundary.txt
cp boundary.txt "$OUT/"
cat boundary.txt
