set -eu
# Media of ui.html. Needs, beside the variables tools/render-media.sh sets:
#   SHOTS     the PNG screenshots taken of dalcy-ui with headless Chromium (listed in the SHOTS table below)
#   DALCY_UI  the dalcy-ui binary the screenshots were taken from
#   UI_COMMIT the dalcy-ui commit it was built from
#
# Every command runs through step, which checks its exit status and that its output is not empty. A value read from a
# command is compared only after step has checked that command (same, field). No checked value comes from a $(...)
# substitution; values are read back from step's log files.
: "${SHOTS:?set SHOTS}" "${DALCY_UI:?set DALCY_UI}" "${UI_COMMIT:?set UI_COMMIT}"
cd "$WORK"
LOG=$WORK/steps
mkdir "$LOG"
fail() { echo "make.sh: $*" >&2; exit 1; }

# step NAME CODE OUTPUT CMD...: run CMD with stdout in $LOG/NAME.out and stderr in $LOG/NAME.err. CMD must exit CODE,
# and OUTPUT must then be a non-empty file: "stdout" or "stderr" for those logs, else a path CMD wrote.
step() {
  local name=$1 code=$2 output=$3 rc=0
  shift 3
  [ -n "$name" ] && [ -n "$code" ] && [ -n "$output" ] && [ "$#" -gt 0 ] || fail "step: bad arguments"
  [ ! -e "$LOG/$name.out" ] || fail "step: name $name used twice"
  "$@" > "$LOG/$name.out" 2> "$LOG/$name.err" || rc=$?
  [ "$rc" -eq "$code" ] || fail "$name ($*): exit $rc, want $code; stderr: $(head -c 400 "$LOG/$name.err")"
  case $output in
    stdout) output=$LOG/$name.out ;;
    stderr) output=$LOG/$name.err ;;
  esac
  [ -s "$output" ] || fail "$name ($*): $output is missing or empty"
}
# same FILE TEXT: the file holds exactly TEXT and a final newline.
same() {
  printf '%s\n' "$2" > "$LOG/want.tmp"
  cmp -s "$LOG/want.tmp" "$1" || fail "$1 is not '$2': $(head -c 400 "$1")"
}
# field NAME FILE FILTER WANT: jq -e FILTER on FILE succeeds and prints exactly WANT.
field() { step "$1" 0 stdout jq -er "$3" "$2"; same "$LOG/$1.out" "$4"; }

# New edit runs `dalcy init --json .` in the opened folder (internal/media/project.go). Run the same command here on
# the same three files.
step mkdir-trip 0 trip mkdir trip
step copy-media 0 trip/thom.mp4 cp media/celia.mp4 media/ship.mp4 media/thom.mp4 trip/
cd trip
step init 0 stdout run init --json .
step init-json 0 "$OUT/init.json" cp "$LOG/init.out" "$OUT/init.json"
field init-project "$OUT/init.json" .project edit.dalcy.yaml
field init-count "$OUT/init.json" '.clips | length' 3
field init-media "$OUT/init.json" '[.clips[].media] | join(",")' celia,ship,thom
field init-ids "$OUT/init.json" '[.clips[].id] | join(",")' clip-1,clip-2,clip-3
field init-frames "$OUT/init.json" '[.clips[].frames] | join(",")' 98,99,144
field init-total "$OUT/init.json" .frames 341
step init-yaml 0 "$OUT/init-project.yaml" cp edit.dalcy.yaml "$OUT/init-project.yaml"
# A second init is refused: the project exists.
step init-again 1 stderr run init .
same "$LOG/init-again.err" 'dalcy: edit.dalcy.yaml exists; use --force to replace it and renumber its clips'
step init-again-txt 0 "$OUT/init-again.txt" cp "$LOG/init-again.err" "$OUT/init-again.txt"
cd ..

# The start-up check, independent of where the host keeps its tools: PATH is /usr/bin plus a folder that holds only
# links to ffmpeg and ffprobe, so dalcy, claude and codex are all missing. /usr/bin must not hold any of the three.
# GNU ls exits 2 when it cannot find a named file; only /usr/bin itself may be listed.
step usr-bin 2 stdout ls -d /usr/bin/dalcy /usr/bin/claude /usr/bin/codex /usr/bin
same "$LOG/usr-bin.out" /usr/bin
step which-ffmpeg 0 stdout command -v ffmpeg
step which-ffprobe 0 stdout command -v ffprobe
read -r ffmpeg_bin < "$LOG/which-ffmpeg.out"
read -r ffprobe_bin < "$LOG/which-ffprobe.out"
step tools-dir 0 tools-only mkdir tools-only
step link-ffmpeg 0 tools-only/ffmpeg ln -s "$ffmpeg_bin" tools-only/ffmpeg
step link-ffprobe 0 tools-only/ffprobe ln -s "$ffprobe_bin" tools-only/ffprobe
step startup 1 stderr env PATH="/usr/bin:$WORK/tools-only" "$DALCY_UI" --no-open trip
same "$LOG/startup.err" 'dalcy-ui: warning: neither claude nor codex is on PATH; the agent drawer will need one of them
dalcy-ui: missing: dalcy is not on PATH; install it with: go install github.com/dalcyhq/dalcy/cmd/dalcy@latest
dalcy-ui: cannot start until the programs above are installed'
[ ! -s "$LOG/startup.out" ] || fail "dalcy-ui printed on stdout"
{ printf '$ dalcy-ui --no-open trip\n'; cat "$LOG/startup.err"; printf 'exit 1\n'; } > "$OUT/startup.txt"
step startup-lines 0 stdout wc -l "$OUT/startup.txt"
same "$LOG/startup-lines.out" "5 $OUT/startup.txt"

# Screenshots. Each row: name, raw shot in $SHOTS, crop ("-" for none) and the size the shipped PNG must have (an
# uncropped raw shot must have it too). Each is quantized to a 256-colour palette, then checked for its pixel size,
# byte count (1 to 204800) and a decode with no errors.
: > "$OUT/shots.txt"
count=0
while read -r name raw crop want; do
  [ -n "$name" ] && [ -n "$raw" ] && [ -n "$crop" ] && [ -n "$want" ] || fail "bad SHOTS row '$name $raw $crop $want'"
  src=$SHOTS/$raw.png
  step "probe-raw-$name" 0 stdout ffprobe -v error -select_streams v:0 -show_entries stream=width,height \
    -of csv=p=0:s=x "$src"
  if [ "$crop" != - ]; then
    step "crop-$name" 0 "$name.png" ffmpeg -hide_banner -loglevel error -y -i "$src" -vf "crop=$crop" "$name.png"
    src=$name.png
  else
    same "$LOG/probe-raw-$name.out" "$want"
  fi
  step "quantize-$name" 0 "$OUT/$name.png" ffmpeg -hide_banner -loglevel error -y -i "$src" \
    -vf "split[a][b];[a]palettegen=max_colors=256:stats_mode=full[p];[b][p]paletteuse=dither=none" "$OUT/$name.png"
  step "probe-$name" 0 stdout ffprobe -v error -select_streams v:0 -show_entries stream=width,height \
    -of csv=p=0:s=x "$OUT/$name.png"
  same "$LOG/probe-$name.out" "$want"
  # The decode must give exactly one frame record, of the bytes a want-sized RGB picture holds.
  step "decode-$name" 0 stdout ffmpeg -hide_banner -v error -i "$OUT/$name.png" -pix_fmt rgb24 -f framemd5 -
  [ ! -s "$LOG/decode-$name.err" ] || fail "$name decodes with errors: $(head -c 400 "$LOG/decode-$name.err")"
  step "records-$name" 0 stdout grep -cv '^#' "$LOG/decode-$name.out"
  same "$LOG/records-$name.out" 1
  frame_bytes=$(( ${want%x*} * ${want#*x} * 3 ))
  step "record-$name" 0 stdout grep -cE "^0, +0, +0, +1, +$frame_bytes, [0-9a-f]{32}\$" "$LOG/decode-$name.out"
  same "$LOG/record-$name.out" 1
  step "bytes-$name" 0 stdout stat -c %s "$OUT/$name.png"
  read -r bytes < "$LOG/bytes-$name.out"
  [[ "$bytes" =~ ^[1-9][0-9]*$ ]] && [ "$bytes" -le 204800 ] || fail "$name: '$bytes' bytes, want 1 to 204800"
  printf '%s.png %s %s\n' "$name" "$want" "$bytes" >> "$OUT/shots.txt"
  count=$((count + 1))
done <<'TABLE'
new-edit-before new-edit-before - 1280x240
new-edit-after new-edit-after - 1217x261
media-cards media-page 1265:470:0:1160 1265x470
timeline timeline - 1217x273
chips chips - 1217x277
viewer-source viewer-source - 1217x478
viewer-draft viewer-draft - 1217x497
viewer-still viewer-still - 1217x497
scopes scopes - 1217x749
scope-check scope-check 1217:700:0:408 1217x700
jobs jobs - 1206x95
TABLE
[ "$count" -eq 11 ] || fail "made $count screenshots, want 11"
step shots-lines 0 stdout wc -l "$OUT/shots.txt"
same "$LOG/shots-lines.out" "11 $OUT/shots.txt"
printf 'dalcy-ui %s\n' "$UI_COMMIT" > "$OUT/ui-commit.txt"
step ui-commit 0 stdout cat "$OUT/ui-commit.txt"
