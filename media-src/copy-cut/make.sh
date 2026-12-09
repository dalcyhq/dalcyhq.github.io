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
  cp "$log" "$OUT/$log"
}
refuse() { # log, status, then the command's arguments; the log holds stdout and stderr
  local log=$1 want=$2 rc=0
  shift 2
  run "$@" > "$log" 2>&1 || rc=$?
  [ "$rc" -eq "$want" ] || { echo "dalcy $* exited $rc, want $want" >&2; return 1; }
  tidy "$log"
  cp "$log" "$OUT/$log"
}

# --- the source, made by ffmpeg from the Tears of Steel clip ---------------------------------------------------------
# 12 s: the 6 s clip played twice, scaled to 640x266, with a keyframe every 2 s (48 frames at 24 fps) and 2 B-frames.
# long.mkv is the same streams in a Matroska file.
ffmpeg -hide_banner -loglevel error -y -stream_loop 1 -i media/thom.mp4 -t 12 -vf scale=640:266 \
  -c:v libx264 -crf 28 -g 48 -keyint_min 48 -sc_threshold 0 -bf 2 -c:a aac -b:a 128k src/long.mp4
ffmpeg -hide_banner -loglevel error -y -i src/long.mp4 -c copy src/long.mkv
for f in src/long.mp4 src/long.mkv; do [ -s "$f" ] || { echo "no $f" >&2; exit 1; }; done

# --- projects --------------------------------------------------------------------------------------------------------
# mkc file media output-file extra-output-lines extra-clip-lines extra-clips: a one-clip copy project, 5.875 s to 7.5 s.
mkc() {
  {
    printf 'version: 1\n\noutput:\n  file: %s\n  size: 640x266\n  fps: 24\n  audio_rate: 48000\n  copy: true\n%s' "$3" "$4"
    printf '\nmedia:\n  clip: %s\n\ntracks:\n  - name: main\n    kind: video\n    clips:\n' "$2"
    printf '      - id: clip\n        media: clip\n        in: 5.875s\n        out: 7.5s\n%s%s' "$5" "$6"
  } > "$1"
  grep -q '^version: 1$' "$1" && grep -q '^  copy: true$' "$1"
}
# What a measure of the source or a copy returns must look like a number, or the build stops.
num() { [[ $1 =~ ^-?[0-9]+(\.[0-9]+)?$ ]] || { echo "not a number: '$1'" >&2; return 1; }; }
md5() { # file frame: the md5 of one decoded picture, by its number in the file
  local v
  v=$(ffmpeg -v error -i "$1" -map 0:v -vf "select=eq(n\,$2)" -fps_mode passthrough -frames:v 1 -f framemd5 - | awk -F, '!/^#/{gsub(/ /,"",$NF); print $NF}')
  [[ $v =~ ^[0-9a-f]{32}$ ]] || { echo "no md5 for frame $2 of $1: '$v'" >&2; return 1; }
  printf '%s' "$v"
}
packets() { # file stream: the number of packets of the stream
  local v
  v=$(ffprobe -v error -count_packets -select_streams "$2" -show_entries stream=nb_read_packets -of csv=p=0 "$1")
  [[ $v =~ ^[0-9]+$ ]] || { echo "no packet count for $1: '$v'" >&2; return 1; }
  printf '%s' "$v"
}
startat() { # file stream: the stream's start time in seconds
  local v
  v=$(ffprobe -v error -select_streams "$2" -show_entries stream=start_time -of csv=p=0 "$1")
  num "$v" && printf '%s' "$v"
}
keys() { # file: the times of the picture packets that are keyframes, in seconds, on one line
  local v
  v=$(ffprobe -v error -select_streams v -show_entries packet=pts_time,flags -of csv=p=0 "$1" | awk -F, '$2 ~ /K/{ if ($1 !~ /^[0-9]+(\.[0-9]+)?$/) { print "bad keyframe time: " $0 > "/dev/stderr"; exit 2 } printf "%s%g", s, $1; s=" " }') || { echo "ffprobe or awk failed on $1" >&2; return 1; }
  [ -n "$v" ] || { echo "no keyframes in $1" >&2; return 1; }
  printf '%s' "$v"
}

# --- the copy, planned, rendered and verified -----------------------------------------------------------------------------
mkc copy.dalcy.yaml src/long.mp4 copy.mp4 "" "" ""
cp copy.dalcy.yaml "$OUT/copy.dalcy.yaml"
ok check.txt check -p copy.dalcy.yaml
ok check-json.txt check -p copy.dalcy.yaml --json
rm -f "$OUT/check-json.txt"   # only its "copy" object is shown
jq -e '.copy' check-json.txt > check-copy.json
cp check-copy.json "$OUT/check-copy.json"
ok render.txt render -p copy.dalcy.yaml
[ -s copy.mp4 ] || { echo "no copy.mp4" >&2; exit 1; }
ok verify.txt verify -p copy.dalcy.yaml copy.mp4

# --- what ffmpeg and ffprobe measure, not dalcy ---------------------------------------------------------------------------------
# The plan says the copy starts at source frame 96 (4 s), and `in` is frame 141 (5.875 s). The first picture of the copy
# must be source frame 96 and its picture 45 must be source frame 141. A file of the same size and codecs is not enough.
s96=$(md5 src/long.mp4 96); s141=$(md5 src/long.mp4 141); c0=$(md5 copy.mp4 0); c45=$(md5 copy.mp4 45)
[ "$s96" != "$s141" ]
# Each measure is assigned first, so a failing ffprobe or ffmpeg stops the build before anything is printed.
vp=$(packets copy.mp4 v:0); ap=$(packets copy.mp4 a:0)
kf=$(keys src/long.mp4); vs=$(startat copy.mp4 v:0); as=$(startat copy.mp4 a:0)
[ -n "$kf" ] && [ -n "$vs" ] && [ -n "$as" ]
yn() { [ "$1" = "$2" ] && echo yes || echo no; }
{
  printf '%-44s%s\n' "keyframes of the source, in seconds" "$kf"
  printf '%-44s%s\n' "picture packets in the copy" "$vp"
  printf '%-44s%s\n' "sound packets in the copy" "$ap"
  printf '%-44s%s\n' "the copy's first picture is source frame 96" "$(yn "$c0" "$s96")"
  printf '%-44s%s\n' "the copy's picture 45 is source frame 141" "$(yn "$c45" "$s141")"
  printf '%-44s%s\n' "picture stream starts at, in seconds" "$vs"
  printf '%-44s%s\n' "sound stream starts at, in seconds" "$as"
} > measures.txt
[ "$(wc -l < measures.txt)" -eq 7 ] && ! grep -q ' no$' measures.txt
cp measures.txt "$OUT/measures.txt"
cat measures.txt
# The pictures: the copy's first picture above the picture at `in`, 640 px wide.
ffmpeg -hide_banner -loglevel error -y -i copy.mp4 -map 0:v -vf "select=eq(n\,0)" -fps_mode passthrough -frames:v 1 first.png
ffmpeg -hide_banner -loglevel error -y -i copy.mp4 -map 0:v -vf "select=eq(n\,45)" -fps_mode passthrough -frames:v 1 atin.png
for f in first.png atin.png; do [ -s "$f" ] || { echo "no $f" >&2; exit 1; }; done
ffmpeg -hide_banner -loglevel error -y -i first.png -i atin.png -filter_complex "[0:v][1:v]vstack" -q:v 3 "$OUT/card.jpg"
[ -s "$OUT/card.jpg" ]

# --- refusals --------------------------------------------------------------------------------------------------------
# Each refusal is a copy of the project above with one change. The change is checked, so a variant never silently equals its base.
bad() { # name, expected line text, then mkc arguments after the file: media output extra-output extra-clip extra-clips
  local name=$1 want=$2
  shift 2
  mkc "bad-$name.dalcy.yaml" "$@"
  cp "bad-$name.dalcy.yaml" "$OUT/bad-$name.dalcy.yaml"
  refuse "refuse-$name.txt" 1 check -p "bad-$name.dalcy.yaml"
  grep -q "$want" "refuse-$name.txt" || { echo "refuse-$name.txt lacks '$want'" >&2; cat "refuse-$name.txt" >&2; return 1; }
}
bad two copy_tracks src/long.mp4 copy.mp4 "" "" $'      - {id: two, media: clip, in: 1s, out: 2s}\n'
bad lead copy_tracks src/long.mp4 copy.mp4 "" $'        at: 1s\n' ""
bad middle copy_tracks src/long.mp4 copy.mp4 "" "" $'      - {id: two, media: clip, in: 1s, out: 2s, at: 4s}\n'
bad effect copy_effects src/long.mp4 bad-effect.mp4 "" $'        effects:\n          - color: {exposure: 0.2}\n' ""
bad speed copy_retime src/long.mp4 copy.mp4 "" $'        speed: 1.5\n' ""
bad encoding copy_output src/long.mp4 copy.mp4 $'  video: {codec: h264, crf: 20}\n' "" ""
bad matroska copy_source src/long.mkv copy.mp4 "" "" ""
bad container copy_container src/long.mp4 copy.mkv "" "" ""
# A size that is not the source's. The size line is changed in a copy of the base project, and the change is checked.
sed 's/^  size: 640x266$/  size: 320x134/' copy.dalcy.yaml > bad-size.dalcy.yaml
grep -q '^  size: 320x134$' bad-size.dalcy.yaml
cp bad-size.dalcy.yaml "$OUT/bad-size.dalcy.yaml"
refuse refuse-size.txt 1 check -p bad-size.dalcy.yaml
grep -q copy_output refuse-size.txt || { cat refuse-size.txt >&2; exit 1; }
# The render options a copy takes none of.
refuse refuse-range.txt 1 render -p copy.dalcy.yaml --range 0s-1s
refuse refuse-draft.txt 1 render -p copy.dalcy.yaml --draft
refuse refuse-chunks.txt 1 render -p copy.dalcy.yaml --chunks 2
refuse refuse-report.txt 1 render -p copy.dalcy.yaml --report
for r in range draft chunks report; do grep -q copy_render "refuse-$r.txt" || { echo "refuse-$r.txt lacks copy_render" >&2; exit 1; }; done
# A refused project is not rendered with an encode: render stops, and no output file exists.
# bad-effect writes to bad-effect.mp4, a path no other run uses, and copy.mp4 must also stay as it was.
before=$(md5sum < copy.mp4)
refuse refuse-render-effect.txt 1 render -p bad-effect.dalcy.yaml
[ ! -e bad-effect.mp4 ] || { echo "the refused render wrote bad-effect.mp4" >&2; exit 1; }
[ "$before" = "$(md5sum < copy.mp4)" ] || { echo "the refused render changed copy.mp4" >&2; exit 1; }
for f in "$OUT"/refuse-*.txt; do [ -s "$f" ] || { echo "$f is empty" >&2; exit 1; }; done

# --- exit statuses -------------------------------------------------------------------------------------------------------
# The fourteen runs the page shows as refused exited 1. Every other run exited 0, which the helpers and run's status enforced.
[ "$(grep -c '^1 ' "$OUT/exits.txt")" -eq 14 ] || { echo "want 14 runs that exit 1" >&2; cat "$OUT/exits.txt" >&2; exit 1; }
cat "$OUT/exits.txt"
