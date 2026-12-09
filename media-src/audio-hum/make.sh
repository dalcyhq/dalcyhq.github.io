set -euo pipefail
cd "$WORK"
# The source: the first 8 s of the interview with 60 Hz hum added by ffmpeg (sines at 60 and 120 Hz, amplitude 0.125
# each), because the interview as recorded has none.
mkdir -p src
ffmpeg -hide_banner -loglevel error -y -t 8 -i "$SRC/interview.mp4" \
  -f lavfi -t 8 -i "sine=f=60:r=48000" -f lavfi -t 8 -i "sine=f=120:r=48000" \
  -filter_complex "[0:a][1:a][2:a]amix=inputs=3:normalize=0[a]" -map 0:v -map "[a]" \
  -c:v libx264 -crf 30 -preset slow -vf scale=640:360 -c:a aac -b:a 160k src/humming.mp4
# A second source, 8 s of white noise (amplitude 0.05) under a gray picture, for the nlm denoiser.
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "color=c=gray:s=640x360:r=24:d=8" \
  -f lavfi -i "anoisesrc=d=8:c=white:a=0.05:r=48000:seed=1" -c:v libx264 -crf 30 -c:a aac -shortest src/hiss.mp4
# meters begin (tools/test-meters.sh runs this part against an ffmpeg that fails)
# Meters. Each prints one finite RMS level in dB and fails when ffmpeg fails or prints no number. Callers assign the
# result to a variable first, so that a failure stops the script before anything is printed.
rms() { # file filter
  local out v
  out=$(ffmpeg -hide_banner -nostats -i "$1" -vn -af "$2" -f null - 2>&1) || { echo "ffmpeg failed on $1" >&2; return 1; }
  v=$(printf '%s\n' "$out" | awk '/RMS level dB/{print $NF; exit}')
  [[ $v =~ ^-?[0-9]+(\.[0-9]+)?$ ]] || { echo "no RMS level for $1: '$v'" >&2; return 1; }
  printf '%.1f' "$v"
}
band() { rms "$1" "bandpass=f=$2:t=q:w=10,astats=measure_overall=RMS_level:measure_perchannel=none"; }
level() { rms "$1" "astats=measure_overall=RMS_level:measure_perchannel=none"; }
report() { # file label
  local a b
  a=$(band "$1" 60)
  b=$(band "$1" 120)
  echo "$2  60 Hz $a dB  120 Hz $b dB"
}
# meters end
cp edit-hum.dalcy.yaml edit.dalcy.yaml
{
run check
run render --json > render.json
cp out.mp4 hum.mp4
run verify --json out.mp4 > verify.json
jq -e '.pass == true and ([.checks[] | select(.name=="hum" and .status=="pass")] | length) == 1' verify.json > /dev/null
jq -r '.checks[] | select(.name=="hum") | "\(.status)  \(.name): \(.message)"' verify.json
} | tee "$OUT/hum-run.txt"
cp edit-nlm.dalcy.yaml edit.dalcy.yaml
{
run check
run render --json > render-nlm.json
} | tee "$OUT/nlm-run.txt"
{
report src/humming.mp4 "source"
report hum.mp4 "hum   "
} | tee "$OUT/bands.txt"
{
before=$(level src/hiss.mp4)
after=$(level out.mp4)
echo "white noise  $before dB"
echo "nlm, 1       $after dB"
} | tee "$OUT/noise-levels.txt"
# Every log the page cites must hold exactly the lines it should, none of them blank. A log that is empty or short stops the build.
logged() { # file lines
  [ "$(wc -l < "$1")" -eq "$2" ] && [ "$(grep -c . "$1")" -eq "$2" ] || { echo "$1 does not hold $2 non-empty lines" >&2; return 1; }
}
logged "$OUT/hum-run.txt" 2
logged "$OUT/nlm-run.txt" 1
logged "$OUT/bands.txt" 2
logged "$OUT/noise-levels.txt" 2
