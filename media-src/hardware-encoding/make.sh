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
  cp "$log" "$OUT/$log"
}
refuse() { # log, status, expected text, then the command's arguments; the log holds stdout and stderr
  local log=$1 want=$2 text=$3 rc=0
  shift 3
  run "$@" > "$log" 2>&1 || rc=$?
  [ "$rc" -eq "$want" ] || { echo "dalcy $* exited $rc, want $want" >&2; cat "$log" >&2; return 1; }
  grep -qF -- "$text" "$log" || { echo "$log lacks '$text'" >&2; cat "$log" >&2; return 1; }
  tidy "$log"
  cp "$log" "$OUT/$log"
}

# --- the machine ------------------------------------------------------------------------------------------------------
# The page says which GPU and driver ran these commands. nvidia-smi names them; the build stops without it.
gpu=$(nvidia-smi --query-gpu=name,driver_version --format=csv,noheader)
[ -n "$gpu" ] || { echo "nvidia-smi named no GPU" >&2; exit 1; }
kernel=$(uname -r)
echo "$gpu" > gpu.txt
echo "$kernel" >> gpu.txt
cp gpu.txt "$OUT/gpu.txt"

# --- projects --------------------------------------------------------------------------------------------------------
# mk file output-file size video-line extra-output-lines: the 4 s ship shot as one clip.
mk() {
  {
    printf 'version: 1\n\noutput:\n  file: %s\n  size: %s\n  fps: 24\n  video: %s\n%s' "$2" "$3" "$4" "$5"
    printf '\nmedia:\n  ship: media/ship.mp4\n\ntracks:\n  - name: main\n    kind: video\n    clips:\n'
    printf '      - id: shot\n        media: ship\n        in: 0s\n        out: 4s\n'
  } > "$1"
  grep -q '^version: 1$' "$1" && grep -qF "  video: $4" "$1"
}

# --- H.264 and H.265 on NVENC, checked, rendered and verified ---------------------------------------------------------
mk h264.dalcy.yaml h264.mp4 960x400 '{codec: h264, hardware: nvenc}' ""
mk h265.dalcy.yaml h265.mp4 960x400 '{codec: h265, hardware: nvenc}' ""
cp h264.dalcy.yaml h265.dalcy.yaml "$OUT/"
ok check-h264.txt check -p h264.dalcy.yaml
ok render-h264.txt render -p h264.dalcy.yaml
ok verify-h264.txt verify -p h264.dalcy.yaml h264.mp4
ok render-h265.txt render -p h265.dalcy.yaml
ok verify-h265.txt verify -p h265.dalcy.yaml h265.mp4
ok draft-h264.txt render -p h264.dalcy.yaml --draft
for f in h264.mp4 h265.mp4; do [ -s "$f" ] || { echo "no $f" >&2; exit 1; }; done

# --- what ffprobe reads from the files, not dalcy --------------------------------------------------------------------
# The encoder tag of the picture stream names the encoder that wrote it. The build stops unless it names NVENC.
tag() { # file
  local v
  v=$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,width,height:stream_tags=encoder -of compact=p=0 "$1")
  [ -n "$v" ] || { echo "ffprobe read nothing from $1" >&2; return 1; }
  printf '%s %s\n' "$1" "$v"
}
{ tag h264.mp4; tag h265.mp4; } > probe.txt
grep -q '^h264.mp4 .*h264_nvenc' probe.txt && grep -q '^h265.mp4 .*hevc_nvenc' probe.txt \
  || { echo "an encoder tag does not name NVENC" >&2; cat probe.txt >&2; exit 1; }
cp probe.txt "$OUT/probe.txt"
cat probe.txt

# The picture: frame 48 (2 s) of the H.264 NVENC render.
ffmpeg -hide_banner -loglevel error -y -i h264.mp4 -map 0:v -vf "select=eq(n\,48)" -fps_mode passthrough -frames:v 1 \
  -q:v 3 "$OUT/card.jpg"
[ -s "$OUT/card.jpg" ]

# --- av1 ---------------------------------------------------------------------------------------------------------------
# Whether av1_nvenc opens depends on the machine, driver and ffmpeg build, so it is tried five times, each in a fresh
# process: a one-frame ffmpeg encode (the same one dalcy runs), then dalcy check. Each exit code is logged, 0 or 1 both
# accepted; any other code stops the build. Nothing about av1 quality or size is measured here.
mk av1.dalcy.yaml av1.mp4 960x400 '{codec: av1, hardware: nvenc}' ""
cp av1.dalcy.yaml "$OUT/av1.dalcy.yaml"
ff=$(ffmpeg -hide_banner -version | head -1)
[ -n "$ff" ] || { echo "no ffmpeg version line" >&2; exit 1; }
{
  printf 'date: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'gpu, driver: %s\n' "$gpu"
  printf 'kernel: %s\n' "$kernel"
  printf '%s\n' "$ff"
} > av1-runs.txt
: > av1-checks.txt
for i in 1 2 3 4 5; do
  rc=0
  ffmpeg -hide_banner -loglevel error -f lavfi -i color=s=960x400:r=30 -frames:v 1 -c:v av1_nvenc -pix_fmt yuv420p \
    -f null - > "ff-$i.txt" 2>&1 || rc=$?
  [ "$rc" -le 1 ] || { echo "ffmpeg run $i exited $rc" >&2; exit 1; }
  printf 'run %d: ffmpeg one-frame av1_nvenc encode exit %d\n' "$i" "$rc" >> av1-runs.txt
  rc=0
  run check -p av1.dalcy.yaml > "check-av1-$i.txt" 2>&1 || rc=$?
  [ "$rc" -le 1 ] || { echo "dalcy check run $i exited $rc" >&2; exit 1; }
  tidy "check-av1-$i.txt"
  printf 'run %d: dalcy check -p av1.dalcy.yaml exit %d\n' "$i" "$rc" >> av1-runs.txt
  { printf 'run %d (exit %d): ' "$i" "$rc"; cat "check-av1-$i.txt"; } >> av1-checks.txt
done
cp av1-runs.txt av1-checks.txt "$OUT/"
cat av1-runs.txt av1-checks.txt

# --- refusals ----------------------------------------------------------------------------------------------------------
# Each refusal is a copy of the H.264 project with one change. mk checks that the video line is the one asked for.
bad() { # name, expected text, size, video line, extra output lines
  local name=$1 want=$2
  shift 2
  mk "bad-$name.dalcy.yaml" h264.mp4 "$@"
  cp "bad-$name.dalcy.yaml" "$OUT/bad-$name.dalcy.yaml"
  refuse "refuse-$name.txt" 1 "$want" check -p "bad-$name.dalcy.yaml"
}
bad vp9 'vp9 has no NVENC encoder' 960x400 '{codec: vp9, hardware: nvenc}' ""
bad name 'is not supported' 960x400 '{codec: h264, hardware: vaapi}' ""
bad crf 'outside 1-51' 960x400 '{codec: h264, hardware: nvenc, crf: 0}' ""
bad preset 'unknown h264 preset' 960x400 '{codec: h264, hardware: nvenc, preset: medium}' ""
bad small 'smaller than 146x50' 144x60 '{codec: h264, hardware: nvenc}' ""
bad large 'larger than 4096x4096' 4352x1800 '{codec: h264, hardware: nvenc}' ""
bad copy 'output.video.hardware' 960x400 '{codec: h264, hardware: nvenc}' $'  copy: true\n'
# A tall, narrow picture: the full size passes, and the --draft size (480 lines high) is refused.
mk tall.dalcy.yaml h264.mp4 200x1000 '{codec: h264, hardware: nvenc}' ""
cp tall.dalcy.yaml "$OUT/tall.dalcy.yaml"
ok check-tall.txt check -p tall.dalcy.yaml
refuse refuse-tall-draft.txt 1 'the --draft picture' check -p tall.dalcy.yaml --draft
refuse refuse-tall-render-draft.txt 1 'the --draft picture' render -p tall.dalcy.yaml --draft
# --chunks with hardware.
refuse refuse-chunks.txt 1 '--chunks cannot be used with output.video.hardware' render -p h264.dalcy.yaml --chunks 2
for f in "$OUT"/refuse-*.txt; do [ -s "$f" ] || { echo "$f is empty" >&2; exit 1; }; done

# --- exit statuses -------------------------------------------------------------------------------------------------------
[ "$(grep -v " av1.dalcy.yaml$" "$OUT/exits.txt" | grep -c "^1 ")" -eq 10 ] || { echo "want 10 runs that exit 1" >&2; cat "$OUT/exits.txt" >&2; exit 1; }
cat "$OUT/exits.txt"
