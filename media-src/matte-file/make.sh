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
  local src=${3:-matte-cut.dalcy.yaml}
  sed -e "$2" "$src" > "matte-$1.dalcy.yaml"
  cmp -s "$src" "matte-$1.dalcy.yaml" && { echo "matte-$1.dalcy.yaml equals $src" >&2; exit 1; }
  return 0
}
still() { # name time project
  run still --at "$2" -p "$3" --json > "still-$1.json"
  nonempty "still-$1.json"
  jq -er .frame "still-$1.json" > "$1.frame"
  cp "$(jq -er .output "still-$1.json")" "$OUT/$1.png"
  nonempty "$OUT/$1.png"
}

# The matte. It stands for a file an editor or a tracker made elsewhere, here made with ffmpeg: the word MATTE in white
# on black, 960x400 at 24 fps for 3 s, moving right at 40 px a second. The files for the refusals each differ from it in
# the one way their refusal names. Each command is written to $OUT/files.txt, which the page quotes, and is then run as
# written, so the page shows what ran.
[ -f /usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf ] || { echo "the DejaVu Sans Bold font is missing" >&2; exit 1; }
: > "$OUT/files.txt"
step() { printf '%s\n' "$1" >> "$OUT/files.txt"; eval "$1"; }
step 'ffmpeg -f lavfi -i "color=c=black:s=960x400:r=24:d=3" -vf "drawtext=fontfile=/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf:text=MATTE:fontsize=200:fontcolor=white:x=10+t*40:y=(h-text_h)/2" -c:v libx264 -pix_fmt yuv420p -crf 12 -an matte.mp4'
step 'ffprobe -v error -select_streams v:0 -show_entries stream=width,height,pix_fmt,r_frame_rate,avg_frame_rate,nb_frames,color_range -of default=noprint_wrappers=1 matte.mp4 > matte-probe.txt'
nonempty matte-probe.txt
cp matte-probe.txt "$OUT/matte-probe.txt"
step 'ffmpeg -f lavfi -i "color=c=black:s=400x400:r=24:d=3" -c:v libx264 -pix_fmt yuv420p -crf 12 -an square.mp4'
step 'ffmpeg -f lavfi -i "color=c=black:s=960x400:r=24:d=2" -vf "drawtext=fontfile=/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf:text=MATTE:fontsize=200:fontcolor=white:x=10+t*40:y=(h-text_h)/2" -c:v libx264 -pix_fmt yuv420p -crf 12 -an short.mp4'
step 'ffmpeg -f lavfi -i "color=c=black:s=960x400:r=24:d=3" -c:v libx264 -pix_fmt yuv420p -crf 12 -an blank.mp4'
step 'ffmpeg -f lavfi -i "color=c=black:s=960x400:r=48:d=4" -vf "drawtext=fontfile=/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf:text=MATTE:fontsize=200:fontcolor=white:x=10+t*40:y=(h-text_h)/2,select='"'"'not(mod(n,3))+not(mod(n,5))'"'"'" -fps_mode vfr -c:v libx264 -pix_fmt yuv420p -crf 12 -an vfr.mp4'
step 'ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate,avg_frame_rate -of default=noprint_wrappers=1 vfr.mp4 > vfr-probe.txt'
nonempty vfr-probe.txt
cp vfr-probe.txt "$OUT/vfr-probe.txt"
step 'true > empty.mp4'
step 'echo "not a video" > notvideo.mp4'
for f in matte square short blank vfr notvideo; do nonempty $f.mp4; done
[ -e empty.mp4 ] && [ ! -s empty.mp4 ] || { echo "empty.mp4 is not an empty file" >&2; exit 1; }

# The two projects and the renders they are compared with.
for p in cut grade; do
  run check -p matte-$p.dalcy.yaml > check-$p.txt
  nonempty check-$p.txt
  cp check-$p.txt "$OUT/check-$p.txt"
  run render -p matte-$p.dalcy.yaml --json > render-$p.json
  nonempty render-$p.json
done
run render -p matte-lower.dalcy.yaml --json > render-lower.json
run render -p matte-plain.dalcy.yaml --json > render-plain.json
nonempty render-lower.json; nonempty render-plain.json
ffmpeg -hide_banner -loglevel error -y -i cut.mp4 -c copy -an "$OUT/cut.mp4"   # the site copy has no sound track
nonempty "$OUT/cut.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 1.5 -i cut.mp4 -frames:v 1 -q:v 4 "$OUT/poster.jpg"
nonempty "$OUT/poster.jpg"
still cut-start 0s matte-cut.dalcy.yaml
still cut-middle 1.5s matte-cut.dalcy.yaml
still cut-end 2.9s matte-cut.dalcy.yaml
still grade-middle 1.5s matte-grade.dalcy.yaml
{ cat cut-start.frame cut-middle.frame cut-end.frame; } | tr '\n' ' ' > cut.frames
nonempty cut.frames
cp cut.frames "$OUT/cut-frames.txt"

# The measurement, at the frames the stills returned: the cut render against the two clips rendered alone, and the
# graded render against the clip with no effect, each read through the matte file.
python3 -I measure.py shape matte.mp4 lower.mp4 plain.mp4 cut.mp4 30 $(cat cut.frames) > measure-cut.txt
nonempty measure-cut.txt
cp measure-cut.txt "$OUT/measure-cut.txt"
python3 -I measure.py grade matte.mp4 plain.mp4 grade.mp4 30 $(cat grade-middle.frame) > measure-grade.txt
nonempty measure-grade.txt
cp measure-grade.txt "$OUT/measure-grade.txt"

# verify: the matte line of the render, with the exit status of verify.
run verify -p matte-cut.dalcy.yaml cut.mp4 > verify-cut.txt
nonempty verify-cut.txt
grep -E '^pass matte:' verify-cut.txt > "$OUT/verify-matte.txt" || { echo "matte did not pass" >&2; exit 1; }
nonempty "$OUT/verify-matte.txt"

# An all-black matte passes check and render, and verify warns.
variant blank 's|file: matte.mp4|file: blank.mp4|' matte-cut.dalcy.yaml
sed -i 's|file: cut.mp4|file: blank-out.mp4|' matte-blank.dalcy.yaml
grep -qF 'blank-out.mp4' matte-blank.dalcy.yaml || { echo "matte-blank.dalcy.yaml keeps its output name" >&2; exit 1; }
run check -p matte-blank.dalcy.yaml > blank-check.txt
nonempty blank-check.txt
cp blank-check.txt "$OUT/blank-check.txt"
run render -p matte-blank.dalcy.yaml --json > render-blank.json
nonempty render-blank.json
run verify -p matte-blank.dalcy.yaml blank-out.mp4 > verify-blank.txt
nonempty verify-blank.txt
grep -E '^warn matte:' verify-blank.txt > "$OUT/verify-blank.txt" || { echo "blank matte did not warn" >&2; exit 1; }
nonempty "$OUT/verify-blank.txt"
ffmpeg -hide_banner -loglevel error -y -ss 1.5 -i blank-out.mp4 -frames:v 1 -q:v 4 blank-frame.jpg
nonempty blank-frame.jpg

# Refusals. Each variant changes the one thing the page names, and check must end with exit status 1 and say so.
variant gone 's|file: matte.mp4|file: gone.mp4|'
expect 1 gone-check.txt "is not a readable file" run check -p matte-gone.dalcy.yaml
variant empty 's|file: matte.mp4|file: empty.mp4|'
expect 1 empty-check.txt "is empty" run check -p matte-empty.dalcy.yaml
variant notvideo 's|file: matte.mp4|file: notvideo.mp4|'
expect 1 notvideo-check.txt "cannot read matte file notvideo.mp4" run check -p matte-notvideo.dalcy.yaml
sed -i "s|$WORK/||g" notvideo-check.txt   # the message names the file by its full path; this keeps the name relative
! grep -qF "$WORK" notvideo-check.txt || { echo "notvideo-check.txt still has the work path" >&2; exit 1; }
variant square 's|file: matte.mp4|file: square.mp4|'
expect 1 square-check.txt "which is not the shape of the clip's" run check -p matte-square.dalcy.yaml
variant short 's|file: matte.mp4|file: short.mp4|'
expect 1 short-check.txt "the clip needs 72" run check -p matte-short.dalcy.yaml
variant vfr 's|file: matte.mp4|file: vfr.mp4|'
expect 1 vfr-check.txt "has a variable frame rate" run check -p matte-vfr.dalcy.yaml
variant shapebeside 's|              matte: {file: matte.mp4}|              matte: {file: matte.mp4}\n              x: 10|'
expect 1 shapebeside-check.txt "takes only \`invert\` beside it" run check -p matte-shapebeside.dalcy.yaml
variant windowbeside 's|                matte: {file: matte.mp4}|                matte: {file: matte.mp4}\n                window: {shape: rect, w: 100, h: 100}|' matte-grade.dalcy.yaml
expect 1 windowbeside-check.txt "a matte is the whole mask" run check -p matte-windowbeside.dalcy.yaml
for f in gone empty notvideo square short vfr shapebeside windowbeside; do cp $f-check.txt "$OUT/$f-check.txt"; done
