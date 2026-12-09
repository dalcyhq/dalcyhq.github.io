set -euo pipefail
cd "$WORK"
# The source: 3 s of the celia shot scaled to 960x400, with grain added by ffmpeg (noise filter, strength 18, changing
# on every frame), because the shot as rendered by Blender has none. It is encoded at a high quality so the grain stays.
mkdir -p src
ffmpeg -hide_banner -loglevel error -y -ss 0.5 -t 3 -i "$SRC/celia.mp4" -an \
  -vf "scale=960:400,noise=alls=18:allf=t+u:all_seed=1" -c:v libx264 -crf 10 -preset slow -pix_fmt yuv420p src/grainy.mp4
cp edit.dalcy.yaml edit-main.dalcy.yaml
{
run check
run render --json > render.json
run verify --json out.mp4 > verify.json
jq -r '.checks[] | select(.name == "noise") | "\(.status)  \(.name): \(.message)"' verify.json
} | tee "$OUT/run.txt"
# The site copy has no sound track and is re-encoded at crf 24: a copy with the render's crf 20 is 5.9 MB, over the
# 2 MB the checker allows, and crf 26 smooths the grain away. Its stills come from the render, not from this copy.
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -an -c:v libx264 -crf 24 -preset slow -pix_fmt yuv420p "$OUT/cut.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 1 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
still() { # name time
  run still --at "$2" --json > s.json
  cp "$(jq -r .output s.json)" "$OUT/$1.png"
}
still grainy 1s
still hqdn3d 3s
still nlmeans 5s
# Crops of the stills at four times their size, so the grain shows: the face and the collar, 200x120 px at (260,60).
for n in grainy hqdn3d nlmeans; do
  ffmpeg -hide_banner -loglevel error -y -i "$OUT/$n.png" -vf "crop=200:120:260:60,scale=800:480:flags=neighbor" "$OUT/$n-crop.png"
done
# The weakest strength: verify reports the noise check for the project above, then for a copy whose hqdn3d clip is
# at strength 0.1.
sed -e '/id: hqdn3d/,/video_denoise/s/video_denoise: {}/video_denoise: {strength: 0.1}/' -e 's/file: out.mp4/file: weak.mp4/' \
  edit.dalcy.yaml > weak.dalcy.yaml
run render -p weak.dalcy.yaml --json > render-weak.json
run verify -p weak.dalcy.yaml --json weak.mp4 > verify-weak.json
jq -r '.checks[] | select(.name == "noise") | "\(.status)  \(.name): \(.message)"' verify-weak.json > "$OUT/noise-weak.txt"
# Values and clips the effect refuses: a strength under 0.1, a method that is not one of the two, a second
# video_denoise on a clip, and a clip with a speed. The page says exit code 1; any other status stops the build.
sed -e '/id: hqdn3d/,/video_denoise/s/video_denoise: {}/video_denoise: {strength: 0.05}/' \
    -e 's/video_denoise: {method: nlmeans}/video_denoise: {method: bm3d}/' edit.dalcy.yaml > bad.dalcy.yaml
cat >> bad.dalcy.yaml <<'EOT'
      - id: twice
        media: grainy
        in: 0s
        out: 1s
        effects:
          - video_denoise: {}
          - video_denoise: {strength: 1}
      - id: slow
        media: grainy
        in: 0s
        out: 1s
        speed: 0.5
        effects:
          - video_denoise: {}
EOT
status=0
run check -p bad.dalcy.yaml > bad-check.txt 2>&1 || status=$?
[ "$status" -eq 1 ] || { echo "check of bad.dalcy.yaml exited $status, want 1" >&2; exit 1; }
cp bad-check.txt "$OUT/bad-check.txt"
