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
}
refuse() { # log, status, then the command's arguments; the log holds stdout and stderr
  local log=$1 want=$2 rc=0
  shift 2
  run "$@" > "$log" 2>&1 || rc=$?
  [ "$rc" -eq "$want" ] || { echo "dalcy $* exited $rc, want $want" >&2; return 1; }
  tidy "$log"
}
png() { [ -s "$1" ] || { echo "no picture at $1" >&2; return 1; }; }
pics() { # log of a sound run (two picture paths, then the levels), name
  local w s
  w=$(sed -n 1p "$1"); s=$(sed -n 2p "$1")
  png "$w"; png "$s"
  cp "$w" "$OUT/$2-wave.png"; cp "$s" "$OUT/$2-spectrum.png"
}
# Measures made with ffmpeg and hz.py, not with dalcy. Each fails when ffmpeg or hz.py fails and prints a number.
hz() { # file start length: the frequency of a pure tone in Hz, from rising zero crossings of 48000 Hz mono samples
  ffmpeg -hide_banner -loglevel error -ss "$2" -t "$3" -i "$1" -vn -ac 1 -ar 48000 -f s16le - | python3 -I "$WORK/hz.py" 48000
}
peakdb() { # file: the peak level over the whole file, in dBFS
  local out v
  out=$(ffmpeg -hide_banner -nostats -i "$1" -vn -af "astats=measure_overall=Peak_level:measure_perchannel=none" -f null - 2>&1) \
    || { echo "ffmpeg failed on $1" >&2; return 1; }
  v=$(printf '%s\n' "$out" | awk '/Peak level dB/{print $NF; exit}')
  [[ $v =~ ^-[0-9]+(\.[0-9]+)?$ ]] || { echo "no peak level for $1: '$v'" >&2; return 1; }
  printf '%s' "$v"
}
startat() { # file: the first time the sound rises above -30 dBFS, in seconds, in a file that starts silent
  local out v
  out=$(ffmpeg -hide_banner -nostats -i "$1" -vn -af "silencedetect=n=-30dB:d=0.1" -f null - 2>&1) \
    || { echo "ffmpeg failed on $1" >&2; return 1; }
  v=$(printf '%s\n' "$out" | awk '/silence_end/{print $5; exit}')
  [[ $v =~ ^[0-9]+(\.[0-9]+)?$ ]] || { echo "no start time for $1: '$v'" >&2; return 1; }
  printf '%s' "$v"
}
ratio() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%.2f", 10^((a-b)/20)}'; }  # level a over level b, both dBFS, as an amplitude ratio
ms() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%+.0f", (a-b)*1000}'; }       # a minus b, in seconds, as milliseconds
dur() { # file: the audio stream's duration in seconds
  local v
  v=$(ffprobe -v error -select_streams a:0 -show_entries stream=duration -of csv=p=0 "$1")
  [[ $v =~ ^[0-9]+\.[0-9]+$ ]] || { echo "no duration for $1: '$v'" >&2; return 1; }
  printf '%.3f' "$v"
}
# A project of one clip. mk file media length speed-lines effect-line extra-output-line
mk() {
  {
    printf 'version: 1\n\noutput:\n  file: %s.mp4\n  size: 640x360\n  fps: 24\n  video: {codec: h264, crf: 30, preset: slow}\n' "${1%.dalcy.yaml}"
    printf '  audio: {codec: aac, bitrate: 320k}\n%s' "$6"
    printf '\nmedia:\n  clip: %s\n\ntracks:\n  - name: main\n    kind: video\n    clips:\n      - id: clip\n        media: clip\n        in: 0s\n        out: %ss\n' "$2" "$3"
    printf '%s' "$4"
    if [ -n "$5" ]; then printf '        effects:\n          - %s\n' "$5"; fi
  } > "$1"
  grep -q '^version: 1$' "$1"
}

# --- sources, made by ffmpeg --------------------------------------------------------------------------------------
# 6 s of a 440 Hz sine at amplitude 0.4 on a gray picture. Both channels carry the same tone.
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "color=c=gray:s=640x360:r=24:d=6" \
  -f lavfi -i "sine=f=440:r=48000:d=6,volume=3.2,pan=stereo|c0=c0|c1=c0" -c:v libx264 -crf 30 -c:a pcm_s16le -shortest src/tone.mkv
# The two bursts: 0.3 s of a sine at amplitude 0.4, starting 1 s into 3 s of silence. 440 Hz is the tone of the sweep the guide
# describes, and 15000 Hz is near the top of the 48 kHz band. The sound is lossless (pcm), so the render's encoder is the only one.
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "color=c=gray:s=640x360:r=24:d=3" \
  -f lavfi -i "sine=f=440:r=48000:d=0.3,volume=3.2,adelay=1000,apad=whole_dur=3,pan=stereo|c0=c0|c1=c0" -c:v libx264 -crf 30 -c:a pcm_s16le -shortest src/burst440.mkv
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "color=c=gray:s=640x360:r=24:d=3" \
  -f lavfi -i "sine=f=15000:r=48000:d=0.3,volume=3.2,adelay=1000,apad=whole_dur=3,pan=stereo|c0=c0|c1=c0" -c:v libx264 -crf 30 -c:a pcm_s16le -shortest src/burst15000.mkv
# 6 s of gray picture with no audio stream.
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "color=c=gray:s=640x360:r=24:d=6" -c:v libx264 -crf 30 -an src/silent.mp4
for f in src/tone.mkv src/burst440.mkv src/burst15000.mkv src/silent.mp4; do [ -s "$f" ] || { echo "no $f" >&2; exit 1; }; done

# --- the filter the effect needs --------------------------------------------------------------------------------------------
# The guide says the effect needs an FFmpeg built with the rubberband filter. This must find it, or the build stops.
ffmpeg -hide_banner -filters 2>&1 | grep ' rubberband ' > rubberband.txt
[ -s rubberband.txt ]
cp rubberband.txt "$OUT/rubberband.txt"

# --- a voice, shifted up 5 semitones --------------------------------------------------------------------------------
run check | tee check.txt
tidy check.txt
cp check.txt "$OUT/check.txt"
cp edit.dalcy.yaml "$OUT/edit.dalcy.yaml"
ok voice-before.txt sound --range 1s-4s --top 4000 media/interview.mp4
pics voice-before.txt voice-before
cp voice-before.txt "$OUT/voice-before.txt"
run render --json > render.json
[ -s render.json ] && [ -s out.mp4 ]
ok voice-after.txt sound --range 1s-4s --top 4000 out.mp4
pics voice-after.txt voice-after
cp voice-after.txt "$OUT/voice-after.txt"
# The card picture: the lower part of the spectrum before above the same part of the spectrum after (rows 290 to 640 of each
# 1444 x 640 picture, which holds DC to about 2000 Hz and the time axis), scaled to 960 px wide.
ffmpeg -hide_banner -loglevel error -y -i "$OUT/voice-before-spectrum.png" -i "$OUT/voice-after-spectrum.png" \
  -filter_complex "[0:v]crop=1444:350:0:290[a];[1:v]crop=1444:350:0:290[b];[a][b]vstack,scale=960:-2" -q:v 3 "$OUT/card.jpg"
[ -s "$OUT/card.jpg" ]

# --- a tone, shifted: the pitch as a number -----------------------------------------------------------------------------
mk tone.dalcy.yaml src/tone.mkv 6 "" "pitch: {semitones: 12}" ""
cp tone.dalcy.yaml "$OUT/tone.dalcy.yaml"
run check -p tone.dalcy.yaml | tee tone-check.txt
tidy tone-check.txt
cp tone-check.txt "$OUT/tone-check.txt"
run render -p tone.dalcy.yaml --json > render-tone.json
sed 's/semitones: 12/semitones: -12/; s/^  file: tone.mp4/  file: down.mp4/' tone.dalcy.yaml > down.dalcy.yaml
grep -q 'semitones: -12' down.dalcy.yaml && grep -q 'file: down.mp4' down.dalcy.yaml
run check -p down.dalcy.yaml | tee down-check.txt
tidy down-check.txt
cp down-check.txt "$OUT/down-check.txt"
cp down.dalcy.yaml "$OUT/down.dalcy.yaml"
run render -p down.dalcy.yaml --json > render-down.json
# Speed 1.5 with no effect (tape), and speed 1.5 with keep: true.
mk tape.dalcy.yaml src/tone.mkv 6 $'        speed: 1.5\n' "" ""
mk keep.dalcy.yaml src/tone.mkv 6 $'        speed: 1.5\n' "pitch: {keep: true}" ""
cp tape.dalcy.yaml keep.dalcy.yaml "$OUT/"
run check -p tape.dalcy.yaml | tee tape-check.txt
run check -p keep.dalcy.yaml | tee keep-check.txt
tidy tape-check.txt; tidy keep-check.txt
cp tape-check.txt keep-check.txt "$OUT/"
run render -p tape.dalcy.yaml --json > render-tape.json
run render -p keep.dalcy.yaml --json > render-keep.json
for f in render-tone.json render-down.json render-tape.json render-keep.json; do [ -s "$f" ] || { echo "$f is empty" >&2; exit 1; }; done
{
  printf '%-40s%s\n' "the source tone, 1 s to 4 s" "$(hz src/tone.mkv 1 3) Hz"
  printf '%-40s%s\n' "semitones 12, 1 s to 4 s" "$(hz tone.mp4 1 3) Hz"
  printf '%-40s%s\n' "semitones -12, 1 s to 4 s" "$(hz down.mp4 1 3) Hz"
  printf '%-40s%s\n' "speed 1.5, no effect, 0.5 s to 3 s" "$(hz tape.mp4 0.5 2.5) Hz, $(dur tape.mp4) s long"
  printf '%-40s%s\n' "speed 1.5 and keep, 0.5 s to 3 s" "$(hz keep.mp4 0.5 2.5) Hz, $(dur keep.mp4) s long"
} > freqs.txt
[ "$(wc -l < freqs.txt)" -eq 5 ] && [ "$(grep -c '[0-9] Hz' freqs.txt)" -eq 5 ]
cp freqs.txt "$OUT/freqs.txt"
cat freqs.txt

# --- a speed ramp takes a shift and refuses keep ------------------------------------------------------------------------
RAMP=$'        speed:\n          - {at: 0f, value: 1}\n          - {at: 48f, value: 1.5}\n'
mk ramp.dalcy.yaml src/tone.mkv 6 "$RAMP" "pitch: {semitones: 3}" ""
cp ramp.dalcy.yaml "$OUT/ramp.dalcy.yaml"
ok ramp-check.txt check -p ramp.dalcy.yaml
cp ramp-check.txt "$OUT/ramp-check.txt"

# --- the burst fixture of the guide, one setting at a time, and the 15000 Hz burst ----------------------------------------
{
  src=$(peakdb src/burst440.mkv); s0=$(startat src/burst440.mkv)
  printf '%-34s%s\n' "the 440 Hz burst, as made" "starts $s0 s, peak $src dBFS"
} > fixture.txt
src=$(peakdb src/burst440.mkv)
mk f1.dalcy.yaml src/burst440.mkv 3 "" "pitch: {semitones: 5}" ""
mk f2.dalcy.yaml src/burst440.mkv 3 $'        speed: 1.5\n' "pitch: {keep: true}" ""
cp f1.dalcy.yaml f2.dalcy.yaml "$OUT/"
run check -p f1.dalcy.yaml | tee f1-check.txt
run check -p f2.dalcy.yaml | tee f2-check.txt
tidy f1-check.txt; tidy f2-check.txt
cp f1-check.txt f2-check.txt "$OUT/"
run render -p f1.dalcy.yaml --json > render-f1.json
run render -p f2.dalcy.yaml --json > render-f2.json
a=$(startat f1.mp4); b=$(startat f2.mp4); pa=$(peakdb f1.mp4); pb=$(peakdb f2.mp4)
{
  cat fixture.txt
  printf '%-34s%s\n' "speed 1, semitones 5" "starts $a s (the speed puts it at 1.000 s, $(ms "$a" 1) ms), peak $(ratio "$pa" "$src") times the source's"
  printf '%-34s%s\n' "speed 1.5, keep" "starts $b s (the speed puts it at 0.667 s, $(ms "$b" 0.6667) ms), peak $(ratio "$pb" "$src") times the source's"
} > fixture-runs.txt
[ "$(wc -l < fixture-runs.txt)" -eq 3 ]
cp fixture-runs.txt "$OUT/fixture-runs.txt"
cat fixture-runs.txt

src=$(peakdb src/burst15000.mkv)
mk h1.dalcy.yaml src/burst15000.mkv 3 $'        speed: 2\n' "pitch: {semitones: 3, keep: true}" ""
mk h2.dalcy.yaml src/burst15000.mkv 3 $'        speed: 2\n' "" ""
cp h1.dalcy.yaml h2.dalcy.yaml "$OUT/"
run check -p h1.dalcy.yaml | tee h1-check.txt
run check -p h2.dalcy.yaml | tee h2-check.txt
tidy h1-check.txt; tidy h2-check.txt
cp h1-check.txt h2-check.txt "$OUT/"
run render -p h1.dalcy.yaml --json > render-h1.json
run render -p h2.dalcy.yaml --json > render-h2.json
pa=$(peakdb h1.mp4); pb=$(peakdb h2.mp4)
{
  printf '%-34s%s\n' "the 15000 Hz burst, as made" "peak $src dBFS"
  printf '%-34s%s\n' "speed 2, keep, semitones 3" "peak $(ratio "$pa" "$src") times the source's"
  printf '%-34s%s\n' "speed 2, no effect" "peak $(ratio "$pb" "$src") times the source's"
} > high.txt
[ "$(wc -l < high.txt)" -eq 3 ]
cp high.txt "$OUT/high.txt"
cat high.txt

# --- refusals -------------------------------------------------------------------------------------------------------
# Each refusal is a copy of a project above with one change. The change is checked, so a variant never silently equals its base.
bad() { # name, media, length, speed-lines, effect-line, extra-output-line
  mk "bad-$1.dalcy.yaml" "$2" "$3" "$4" "$5" "$6"
  cp "bad-$1.dalcy.yaml" "$OUT/bad-$1.dalcy.yaml"
  refuse "$OUT/refuse-$1.txt" 1 check -p "bad-$1.dalcy.yaml"
}
bad semitones src/tone.mkv 6 "" "pitch: {semitones: 13}" ""
bad decimals src/tone.mkv 6 "" "pitch: {semitones: 0.125}" ""
bad zero src/tone.mkv 6 "" "pitch: {semitones: 0}" ""
bad keep-nospeed src/tone.mkv 6 "" "pitch: {keep: true}" ""
bad keep-ramp src/tone.mkv 6 "$RAMP" "pitch: {keep: true}" ""
bad fast src/tone.mkv 6 $'        speed: 2.5\n' "pitch: {semitones: 5}" ""
bad slow src/tone.mkv 6 $'        speed: 0.5\n' "pitch: {semitones: 5}" ""
bad rate src/tone.mkv 6 "" "pitch: {semitones: 5}" $'  audio_rate: 32000\n'
bad nosound src/silent.mp4 6 "" "pitch: {semitones: 5}" ""
bad field src/tone.mkv 6 "" "pitch: {tone: 5}" ""
grep -q 'semitones: 13' "$OUT/bad-semitones.dalcy.yaml" && grep -q 'semitones: 0.125' "$OUT/bad-decimals.dalcy.yaml" \
  && grep -q 'speed: 2.5' "$OUT/bad-fast.dalcy.yaml" && grep -q 'audio_rate: 32000' "$OUT/bad-rate.dalcy.yaml"
refuse "$OUT/refuse-otio.txt" 1 export otio -p tone.dalcy.yaml -o tone.otio
[ ! -e tone.otio ] || { echo "the export wrote a file" >&2; exit 1; }

# --- exit statuses -------------------------------------------------------------------------------------------------------
# The eleven runs the page shows as refused exited 1. Every other run exited 0, which the helpers and run's status enforced.
[ "$(grep -c '^1 ' "$OUT/exits.txt")" -eq 11 ] || { echo "want 11 runs that exit 1" >&2; cat "$OUT/exits.txt" >&2; exit 1; }
cat "$OUT/exits.txt"
