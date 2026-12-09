set -euo pipefail
cd "$WORK"

# --- helpers -------------------------------------------------------------------------------------------------------
# Every log the page shows is made by one of these. A command that was meant to succeed must exit 0 and print something;
# a refusal must exit with the status the page says and print something. Any other result stops the build.
# The build ran in a scratch directory, and dalcy prints absolute paths. $WORK is replaced by "." in every log.
tidy() { # file
  grep -q '[^[:space:]]' "$1" || { echo "$1 is empty or blank" >&2; return 1; }
  sed -i "s|$WORK|.|g" "$1"
  if grep -q "/home/" "$1"; then echo "$1 still holds a home path" >&2; return 1; fi
}
# exact log regex...: the log must have exactly one line per regex, in order, and each line must match its regex.
# mapfile reads every line, blank ones included, so a blank, missing, extra or repeated line stops the build.
exact() {
  local log=$1 i=0 re
  shift
  local -a lines
  mapfile -t lines < "$log"
  [ "${#lines[@]}" -eq "$#" ] || { echo "$log: has ${#lines[@]} lines, want $#" >&2; cat "$log" >&2; return 1; }
  for re in "$@"; do
    [[ ${lines[$i]} =~ $re ]] || { echo "$log: line $((i + 1)) '${lines[$i]}' does not match '$re'" >&2; return 1; }
    i=$((i + 1))
  done
}
ok() { # log, name of an array of line regexes, then the command's arguments; the log holds stdout only
  local log=$1 rc=0
  local -n want=$2
  shift 2
  run "$@" > "$log" || rc=$?
  [ "$rc" -eq 0 ] || { echo "dalcy $* exited $rc, want 0" >&2; return 1; }
  tidy "$log"
  exact "$log" "${want[@]}"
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
# Every measure in this script is assigned first, so a failing command stops the build (set -e), and then checked
# against the form the page expects before it is printed or compared.
gpu=$(nvidia-smi --query-gpu=name,driver_version --format=csv,noheader)
[[ $gpu =~ ^NVIDIA\ [^,]+,\ [0-9]+\.[0-9]+$ ]] || { echo "nvidia-smi gave '$gpu', want 'NVIDIA <name>, <driver>'" >&2; exit 1; }
kernel=$(uname -r)
[[ $kernel =~ -microsoft-standard-WSL2$ ]] || { echo "kernel '$kernel' is not WSL2, which the page says" >&2; exit 1; }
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
# The lines the page cites. A check line names the check and has a message that is not blank; the format line is
# exact, because the page reads the codec and size from it.
summary() { printf '^%s\\.dalcy\\.yaml: ok: 1 clips, 96 frames \\(4s\\) at %s, 24 fps$' "$1" "$2"; }
rendered() { printf '^\\./%s: 96 frames in [0-9]+\\.[0-9]+s$' "$1"; }
p() { printf '^pass %s: [^[:space:]].*[^[:space:]]$' "$1"; }
format() { printf '^pass format: file is 960x400 24 fps %s, aac 48000 Hz 2 ch; output says 960x400 24 fps %s, aac 48000 Hz 2 ch$' "$1" "$1"; }
CHECK_H264=("$(summary h264 960x400)")
CHECK_AV1=("$(summary av1 960x400)")
CHECK_TALL=("$(summary tall 200x1000)")
VERIFY_H264=("$(p video_length)" "$(p audio_length)" "$(p frame_count)" "$(format h264)" "$(p container)"
  "$(p black)" "$(p silence)" "$(p cuts)")
VERIFY_H265=("$(p video_length)" "$(p audio_length)" "$(p frame_count)" "$(format hevc)" "$(p container)"
  "$(p codec_tag)" "$(p black)" "$(p silence)" "$(p cuts)")
RENDER_H264=("$(rendered 'h264\.mp4')" '^\./\.dalcy/graph\.txt$' "${VERIFY_H264[@]}")
RENDER_H265=("$(rendered 'h265\.mp4')" '^\./\.dalcy/graph\.txt$' "${VERIFY_H265[@]}")
DRAFT_H264=("$(rendered '\.dalcy/preview/draft\.mp4')" '^\./\.dalcy/preview/draft\.graph\.txt$')
ok check-h264.txt CHECK_H264 check -p h264.dalcy.yaml
ok render-h264.txt RENDER_H264 render -p h264.dalcy.yaml
ok verify-h264.txt VERIFY_H264 verify -p h264.dalcy.yaml h264.mp4
ok render-h265.txt RENDER_H265 render -p h265.dalcy.yaml
ok verify-h265.txt VERIFY_H265 verify -p h265.dalcy.yaml h265.mp4
ok draft-h264.txt DRAFT_H264 render -p h264.dalcy.yaml --draft

# --- what ffprobe reads from the files, not dalcy --------------------------------------------------------------------
# The encoder tag of the picture stream names the encoder that wrote it. Each line must hold every field in full:
# the codec, the size and an encoder tag that names the NVENC encoder. The draft keeps 960x400, because a draft
# scales down only a picture taller than 480 lines.
tag() { # file codec size encoder
  local v w h
  w=${3%x*}; h=${3#*x}
  v=$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,width,height:stream_tags=encoder -of compact=p=0 "$1")
  [[ $v =~ ^codec_name=$2\|width=$w\|height=$h\|tag:encoder=Lavc[0-9.]+\ $4$ ]] \
    || { echo "ffprobe gave '$v' for $1, want codec $2, size $3 and encoder $4" >&2; return 1; }
  printf '%s %s\n' "$1" "$v" >> probe.txt
}
: > probe.txt
tag h264.mp4 h264 960x400 h264_nvenc
tag h265.mp4 hevc 960x400 hevc_nvenc
tag .dalcy/preview/draft.mp4 h264 960x400 h264_nvenc
n=$(wc -l < probe.txt)
[ "$n" -eq 3 ] || { echo "probe.txt has $n lines, want 3" >&2; exit 1; }
cp probe.txt "$OUT/probe.txt"
cat probe.txt

# The picture: frame 48 (2 s) of the H.264 NVENC render. The JPEG is made in the work directory and copied only after
# it decodes with no error, is 960x400, and is close to the same frame decoded losslessly (SSIM at least 0.9).
ffmpeg -hide_banner -loglevel error -y -i h264.mp4 -map 0:v -vf "select=eq(n\,48)" -fps_mode passthrough -frames:v 1 frame48.png
ffmpeg -hide_banner -loglevel error -y -i frame48.png -q:v 3 "$WORK/card.jpg"
derr=$(ffmpeg -hide_banner -v error -i "$WORK/card.jpg" -f null - 2>&1)
[ -z "$derr" ] || { echo "card.jpg does not decode cleanly: $derr" >&2; exit 1; }
size=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 "$WORK/card.jpg")
[ "$size" = 960x400 ] || { echo "card.jpg is '$size', want 960x400" >&2; exit 1; }
ssimlog=$(ffmpeg -hide_banner -i "$WORK/card.jpg" -i frame48.png -lavfi "[0:v]format=yuv420p[a];[1:v]format=yuv420p[b];[a][b]ssim" -f null - 2>&1)
ssim=$(printf '%s\n' "$ssimlog" | sed -n 's/.*SSIM .* All:\([0-9.]*\) .*/\1/p')
[[ $ssim =~ ^[01]\.[0-9]+$ ]] || { echo "no SSIM for card.jpg: '$ssim'" >&2; exit 1; }
awk -v v="$ssim" 'BEGIN { exit !(v >= 0.9) }' || { echo "card.jpg SSIM $ssim is below 0.9" >&2; exit 1; }
cp "$WORK/card.jpg" "$OUT/card.jpg"

# --- av1 ---------------------------------------------------------------------------------------------------------------
# Whether av1_nvenc opens depends on the machine, driver and ffmpeg build, so it is tried five times, each in a fresh
# process: a one-frame ffmpeg encode (the same one dalcy runs), then dalcy check. Each exit code is logged, 0 or 1 both
# accepted; any other code stops the build. Nothing about av1 quality or size is measured here.
mk av1.dalcy.yaml av1.mp4 960x400 '{codec: av1, hardware: nvenc}' ""
cp av1.dalcy.yaml "$OUT/av1.dalcy.yaml"
ffv=$(ffmpeg -hide_banner -version)
ff=${ffv%%$'\n'*}
[[ $ff =~ ^ffmpeg\ version\ [^\ ]+\  ]] || { echo "no ffmpeg version line: '$ff'" >&2; exit 1; }
when=$(date -u +%Y-%m-%dT%H:%M:%SZ)
[[ $when =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || { echo "date gave '$when'" >&2; exit 1; }
{
  printf 'date: %s\n' "$when"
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
  # A check that exits 0 prints the one summary line; one that exits 1 names the encoder that did not open.
  if [ "$rc" -eq 0 ]; then
    exact "check-av1-$i.txt" "${CHECK_AV1[@]}"
  else
    grep -qF 'output.video.hardware: av1_nvenc does not open on this machine' "check-av1-$i.txt" \
      || { echo "check-av1-$i.txt exited 1 without the open refusal" >&2; cat "check-av1-$i.txt" >&2; exit 1; }
  fi
  printf 'run %d: dalcy check -p av1.dalcy.yaml exit %d\n' "$i" "$rc" >> av1-runs.txt
  { printf 'run %d (exit %d): ' "$i" "$rc"; cat "check-av1-$i.txt"; } >> av1-checks.txt
done
# Ten run lines, each with exit 0 or 1, and five check lines.
n=$(grep -cE '^run [1-5]: (ffmpeg one-frame av1_nvenc encode|dalcy check -p av1.dalcy.yaml) exit [01]$' av1-runs.txt)
[ "$n" -eq 10 ] || { echo "av1-runs.txt has $n run lines, want 10" >&2; exit 1; }
n=$(wc -l < av1-checks.txt)
[ "$n" -eq 5 ] || { echo "av1-checks.txt has $n lines, want 5" >&2; exit 1; }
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
ok check-tall.txt CHECK_TALL check -p tall.dalcy.yaml
refuse refuse-tall-draft.txt 1 'the --draft picture' check -p tall.dalcy.yaml --draft
refuse refuse-tall-render-draft.txt 1 'the --draft picture' render -p tall.dalcy.yaml --draft
# --chunks with hardware.
refuse refuse-chunks.txt 1 '--chunks cannot be used with output.video.hardware' render -p h264.dalcy.yaml --chunks 2
for f in "$OUT"/refuse-*.txt; do [ -s "$f" ] || { echo "$f is empty" >&2; exit 1; }; done

# --- exit statuses -------------------------------------------------------------------------------------------------------
# Every line is "<status> dalcy ...". Besides the five av1 checks, ten runs exit 1 and the rest exit 0.
n=$(wc -l < "$OUT/exits.txt")
[ "$n" -eq 22 ] || { echo "exits.txt has $n lines, want 22" >&2; exit 1; }
n=$(grep -cE '^[01] dalcy ' "$OUT/exits.txt")
[ "$n" -eq 22 ] || { echo "exits.txt has $n lines of status 0 or 1, want 22" >&2; cat "$OUT/exits.txt" >&2; exit 1; }
rest=$(grep -v ' av1.dalcy.yaml$' "$OUT/exits.txt")
ones=$(printf '%s\n' "$rest" | grep -c '^1 ')
[ "$ones" -eq 10 ] || { echo "want 10 runs that exit 1, got $ones" >&2; cat "$OUT/exits.txt" >&2; exit 1; }
cat "$OUT/exits.txt"
