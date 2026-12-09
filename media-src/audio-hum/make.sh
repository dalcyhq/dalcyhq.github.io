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
# Level of the sound in a narrow band (Q 10) around a frequency, with ffmpeg's band meter.
band() { # file freq
  ffmpeg -hide_banner -nostats -i "$1" -vn -af "bandpass=f=$2:t=q:w=10,astats=measure_overall=RMS_level:measure_perchannel=none" -f null - 2>&1 |
    awk '/RMS level dB/{print $NF; found=1; exit} END{exit !found}'
}
report() { # file label
  printf '%s' "$2"; for f in 60 120; do printf '  %s Hz %.1f dB' "$f" "$(band "$1" "$f")"; done; echo
}
level() { # file: overall RMS level in dB
  ffmpeg -hide_banner -nostats -i "$1" -vn -af astats=measure_overall=RMS_level:measure_perchannel=none -f null - 2>&1 |
    awk '/RMS level dB/{printf "%.1f", $NF; found=1; exit} END{exit !found}'
}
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
echo "white noise  $(level src/hiss.mp4) dB"
echo "nlm, 1       $(level out.mp4) dB"
} | tee "$OUT/noise-levels.txt"
