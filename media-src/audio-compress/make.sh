set -euo pipefail
cd "$WORK"
# The source: the first 10 s of the interview, with the first 5 s lowered to 0.2 of their amplitude by ffmpeg, to widen
# the level difference between the halves. The interview as recorded has a smaller difference, which levels.txt logs.
mkdir -p src
ffmpeg -hide_banner -loglevel error -y -t 10 -i "$SRC/interview.mp4" \
  -af "volume='if(lt(t,5),0.2,1)':eval=frame" -vf scale=640:360 \
  -c:v libx264 -crf 30 -preset slow -c:a aac -b:a 160k src/uneven.mp4
# Meter: the overall RMS level in dB of 5 s of a file's sound from a start time. It fails when ffmpeg fails or prints no
# number, and callers assign the result to a variable first, so that a failure stops the script before anything is printed.
span() { # file start
  local out v
  out=$(ffmpeg -hide_banner -nostats -ss "$2" -t 5 -i "$1" -vn \
    -af "astats=measure_overall=RMS_level:measure_perchannel=none" -f null - 2>&1) || { echo "ffmpeg failed on $1" >&2; return 1; }
  v=$(printf '%s\n' "$out" | awk '/RMS level dB/{print $NF; exit}')
  [[ $v =~ ^-?[0-9]+(\.[0-9]+)?$ ]] || { echo "no RMS level for $1: '$v'" >&2; return 1; }
  printf '%.1f' "$v"
}
{
run check
run render --json > render.json
run verify --json out.mp4 > verify.json
jq -r '.checks[] | select(.name == "compress") | "\(.status)  \(.name): \(.message)"' verify.json
} | tee "$OUT/compress-run.txt"
{
a=$(span "$SRC/interview.mp4" 0)
b=$(span "$SRC/interview.mp4" 5)
echo "interview   first 5 s $a dB  last 5 s $b dB"
a=$(span src/uneven.mp4 0)
b=$(span src/uneven.mp4 5)
echo "lowered     first 5 s $a dB  last 5 s $b dB"
a=$(span out.mp4 0)
b=$(span out.mp4 5)
echo "compressed  first 5 s $a dB  last 5 s $b dB"
} | tee "$OUT/levels.txt"
# A copy whose threshold is 0 dB and whose ratio is 1.1 does not narrow the spread, so verify warns.
sed -e 's/compress: {.*}/compress: {threshold: 0, ratio: 1.1}/' -e 's/file: out.mp4/file: weak.mp4/' \
    edit.dalcy.yaml > weak.dalcy.yaml
run render -p weak.dalcy.yaml --json > render-weak.json
run verify -p weak.dalcy.yaml --json weak.mp4 > verify-weak.json
jq -r '.checks[] | select(.name == "compress") | "\(.status)  \(.name): \(.message)"' verify-weak.json | tee "$OUT/weak-verify.txt"
# A compress on a track instead of a clip, here on the music track. verify has no compress line for it.
{
run check -p track.dalcy.yaml
run render -p track.dalcy.yaml --json > render-track.json
run verify -p track.dalcy.yaml --json track.mp4 > verify-track.json
echo "compress lines in verify: $(jq '[.checks[] | select(.name == "compress")] | length' verify-track.json)"
} | tee "$OUT/track-run.txt"
# Refusals: a threshold above 0, a missing ratio and an unknown field. Each ends with exit status 1.
refuse() { # name sed-expression
  local status=0
  sed -e "$2" edit.dalcy.yaml > "$1.dalcy.yaml"
  run check -p "$1.dalcy.yaml" > "$1-check.txt" 2>&1 || status=$?
  [ "$status" -eq 1 ] || { echo "check of $1.dalcy.yaml exited $status, want 1" >&2; exit 1; }
}
refuse bad-threshold 's/threshold: -40/threshold: 5/'
refuse bad-missing 's/ratio: 6, //'
refuse bad-field 's/makeup: 12/gain: 12/'
cat bad-threshold-check.txt bad-missing-check.txt bad-field-check.txt > "$OUT/refusals.txt"
# The OTIO export keeps the clip's compress in metadata.dalcy and warns on stderr.
status=0
run export otio -o out.otio > /dev/null 2> export.txt || status=$?
[ "$status" -eq 0 ] || { echo "export exited $status, want 0" >&2; exit 1; }
cp export.txt "$OUT/export.txt"
# Every log the page cites must hold exactly the lines it should, none of them blank. A log that is empty or short stops the build.
logged() { # file lines
  [ "$(wc -l < "$1")" -eq "$2" ] && [ "$(grep -c . "$1")" -eq "$2" ] || { echo "$1 does not hold $2 non-empty lines" >&2; return 1; }
}
logged "$OUT/compress-run.txt" 2
logged "$OUT/levels.txt" 3
logged "$OUT/weak-verify.txt" 1
logged "$OUT/track-run.txt" 2
logged "$OUT/refusals.txt" 3
logged "$OUT/export.txt" 1
