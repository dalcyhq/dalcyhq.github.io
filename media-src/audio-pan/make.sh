set -euo pipefail
cd "$WORK"
# meters begin (tools/test-meters.sh runs this part against an ffmpeg that fails)
# Meters. sides prints the RMS level in dB of the left and right channel over a stretch of a file, and fails when
# ffmpeg fails or does not print two levels. row prints one labelled log line and fails when sides does. Call row as a
# command of its own, never inside $(...) or a pipe, so that a failure stops the script before the line is written.
fmt() { if [ "$1" = "-inf" ]; then printf -- '-inf'; else printf '%.1f' "$1"; fi; }
sides() { # file start length
  local out v l r
  out=$(ffmpeg -hide_banner -nostats -ss "$2" -t "$3" -i "$1" -vn \
    -af "astats=measure_overall=none:measure_perchannel=RMS_level" -f null - 2>&1) || { echo "ffmpeg failed on $1" >&2; return 1; }
  v=$(printf '%s\n' "$out" | awk '/RMS level dB/{printf "%s ", $NF}') || return 1
  [[ $v =~ ^(-?[0-9]+(\.[0-9]+)?|-inf)\ (-?[0-9]+(\.[0-9]+)?|-inf)\ $ ]] || { echo "no two RMS levels for $1: '$v'" >&2; return 1; }
  # shellcheck disable=SC2086
  set -- $v
  l=$(fmt "$1") || return 1
  r=$(fmt "$2") || return 1
  printf 'left %s dB  right %s dB' "$l" "$r"
}
row() { # label file start length
  local v
  v=$(sides "$2" "$3" "$4") || return 1
  [ -n "$v" ] || { echo "empty meter line for $1" >&2; return 1; }
  printf '%-25s%s\n' "$1" "$v"
}
# meters end

{
row "source, 0 s to 6 s" media/interview.mp4 0 6
row "source, 0 s to 1 s" media/interview.mp4 0 1
row "source, 5 s to 6 s" media/interview.mp4 5 1
} > source-levels.txt

run check | tee check.txt
run render --json > render.json
cp out.mp4 minus1.mp4
row "pan -1, 0 s to 6 s" minus1.mp4 0 6 > minus1-levels.txt

# The same project with pan 0.5 and nothing else changed.
sed -e 's/pan: -1/pan: 0.5/' edit.dalcy.yaml > half.dalcy.yaml
run render -p half.dalcy.yaml --json > render-half.json
cp out.mp4 half.mp4
row "pan 0.5, 0 s to 6 s" half.mp4 0 6 > half-levels.txt

# The same project with keyframes from -1 at 0 s to 1 at 6 s and nothing else changed.
sed -e 's/pan: -1/pan: [{at: 0s, value: -1}, {at: 6s, value: 1}]/' edit.dalcy.yaml > sweep.dalcy.yaml
run check -p sweep.dalcy.yaml | tee sweep-check.txt
run render -p sweep.dalcy.yaml --json > render-sweep.json
cp out.mp4 sweep.mp4
{
row "sweep, 0 s to 1 s" sweep.mp4 0 1
row "sweep, 5 s to 6 s" sweep.mp4 5 1
} > sweep-levels.txt

# A silent clip: 6 s of gray picture with no audio stream, made by ffmpeg.
mkdir -p src
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "color=c=gray:s=640x360:r=24:d=6" -c:v libx264 -crf 30 -an src/silent.mp4
# Two clips with a pan the project file refuses: 2 on the interview, and 0.5 on the clip with no sound.
cat > bad.dalcy.yaml <<'YAML'
version: 1

output:
  file: bad.mp4
  size: 640x360
  fps: 24
  video: {codec: h264, crf: 30, preset: slow}

media:
  interview: media/interview.mp4
  silent: src/silent.mp4

tracks:
  - name: main
    kind: video
    clips:
      - id: interview
        media: interview
        in: 0s
        out: 6s
        effects:
          - pan: 2
      - id: silent
        media: silent
        in: 0s
        out: 6s
        effects:
          - pan: 0.5
YAML
# The page says exit code 1 here; any other status stops the build.
status=0
run check -p bad.dalcy.yaml > bad-check.txt 2>&1 || status=$?
[ "$status" -eq 1 ] || { echo "check of bad.dalcy.yaml exited $status, want 1" >&2; exit 1; }
cp bad-check.txt "$OUT/bad-check.txt"

cat source-levels.txt minus1-levels.txt half-levels.txt sweep-levels.txt > "$OUT/levels.txt"
cp check.txt "$OUT/check.txt"
cp sweep-check.txt "$OUT/sweep-check.txt"
# Every log the page cites must hold exactly the lines it should, each of the right shape. A log that is empty or has a
# short or blank line stops the build.
want() { # file lines pattern
  local n
  n=$(grep -c . "$1") || n=0
  [ "$n" -eq "$2" ] && [ "$(wc -l < "$1")" -eq "$2" ] || { echo "$1 has $n non-empty lines, want $2" >&2; return 1; }
  if grep -Ev "$3" "$1" > /dev/null; then echo "$1 has a line that does not match $3" >&2; return 1; fi
}
level_line='^[a-z0-9., -]+ +left (-[0-9]+\.[0-9]|-inf) dB  right (-[0-9]+\.[0-9]|-inf) dB$'
want "$OUT/levels.txt" 7 "$level_line"
want "$OUT/check.txt" 1 '^edit\.dalcy\.yaml: ok: 1 clips, 144 frames \(6s\) at 640x360, 24 fps$'
want "$OUT/sweep-check.txt" 1 '^sweep\.dalcy\.yaml: ok: 1 clips, 144 frames \(6s\) at 640x360, 24 fps$'
want "$OUT/bad-check.txt" 2 '^bad\.dalcy\.yaml:[0-9]+:[0-9]+: error: .*pan: '
[ -s render.json ] && [ -s render-half.json ] && [ -s render-sweep.json ] || { echo "a render printed no JSON" >&2; exit 1; }
# Six commands ran: five exited 0 and the refused check exited 1.
[ "$(grep -c . "$OUT/exits.txt")" -eq 6 ] && [ "$(grep -c '^0 ' "$OUT/exits.txt")" -eq 5 ] || { echo "unexpected exit statuses" >&2; exit 1; }
cat "$OUT/levels.txt"
