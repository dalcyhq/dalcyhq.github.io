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
png() { # a picture dalcy wrote must exist and not be empty
  [ -s "$1" ] || { echo "no picture at $1" >&2; return 1; }
}
# The two picture paths are the first two lines of a text run.
pics() { # log, name
  local w s
  w=$(sed -n 1p "$1")
  s=$(sed -n 2p "$1")
  png "$w"; png "$s"
  cp "$w" "$OUT/$2-wave.png"
  cp "$s" "$OUT/$2-spectrum.png"
}
# A text run prints three lines: the two pictures, then the levels.
shape() { # log
  [ "$(wc -l < "$1")" -eq 3 ] && [ "$(grep -c . "$1")" -eq 3 ] || { echo "$1 is not three lines" >&2; return 1; }
  grep -q '^measured over ' <(sed -n 3p "$1") || { echo "$1 line 3 has no levels" >&2; return 1; }
}

# --- sources -------------------------------------------------------------------------------------------------------
# The first 8 s of the interview with 60 Hz hum added by ffmpeg (sines at 60 and 120 Hz, amplitude 0.125 each), as on
# the audio finishing page, because the interview as recorded has none.
ffmpeg -hide_banner -loglevel error -y -t 8 -i "$SRC/interview.mp4" \
  -f lavfi -t 8 -i "sine=f=60:r=48000" -f lavfi -t 8 -i "sine=f=120:r=48000" \
  -filter_complex "[0:a][1:a][2:a]amix=inputs=3:normalize=0[a]" -map 0:v -map "[a]" \
  -c:v libx264 -crf 30 -preset slow -vf scale=640:360 -c:a aac -b:a 160k src/humming.mp4
# 6 s of gray picture with no audio stream, and 4 s of digital silence.
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "color=c=gray:s=640x360:r=24:d=6" -c:v libx264 -crf 30 -an src/silent.mp4
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "anullsrc=r=48000:cl=stereo" -t 4 src/zero.wav
[ -s src/humming.mp4 ] && [ -s src/silent.mp4 ] && [ -s src/zero.wav ]

# --- the timeline's mix: pan -1 on the interview, so the right channel is silent -----------------------------------
run check | tee check.txt
tidy check.txt
cp check.txt "$OUT/check.txt"
ok pan-sound.txt sound --range 1s-4s
shape pan-sound.txt
pics pan-sound.txt pan
cp pan-sound.txt "$OUT/pan-sound.txt"
# The same pictures again: refused without --force, then replaced with it.
refuse "$OUT/exists.txt" 1 sound --range 1s-4s --top 8000
ok pan-sound.json sound --range 1s-4s --force --json
cp pan-sound.json "$OUT/pan-sound.json"
jq -e '.measured == true and .scale == "dBFS" and (.channels | length) == 2' pan-sound.json > /dev/null

# The same span written in frames (24 fps) is the same span: the run prints exactly what the seconds run printed.
ok pan-frames.txt sound --range 24f-96f --force
cmp pan-frames.txt pan-sound.txt
cp pan-frames.txt "$OUT/pan-frames.txt"

# --- a file: the hum, before and after the hum effect --------------------------------------------------------------
ok hum-before.txt sound --range 1s-5s --top 1000 src/humming.mp4
shape hum-before.txt
pics hum-before.txt hum-before
cp hum-before.txt "$OUT/hum-before.txt"
run check -p hum.dalcy.yaml | tee hum-check.txt
tidy hum-check.txt
cp hum-check.txt "$OUT/hum-check.txt"
run render -p hum.dalcy.yaml --json > hum-render.json
[ -s hum-render.json ] && [ -s out.mp4 ]
ok hum-after.txt sound --range 1s-5s --top 1000 out.mp4
shape hum-after.txt
pics hum-after.txt hum-after
cp hum-after.txt "$OUT/hum-after.txt"
# The picture on the features card: the spectrum of the hum, scaled down.
ffmpeg -hide_banner -loglevel error -y -i "$OUT/hum-before-spectrum.png" -vf scale=960:-2 -q:v 3 "$OUT/card.jpg"
[ -s "$OUT/card.jpg" ]

# --- a silent span exits 0 and says it measured nothing --------------------------------------------------------------
ok zero.txt sound --range 1s-3s src/zero.wav
[ "$(wc -l < zero.txt)" -eq 3 ] && sed -n 3p zero.txt | grep -q '^not measured: '
cp zero.txt "$OUT/zero.txt"
png "$(sed -n 1p zero.txt)"; png "$(sed -n 2p zero.txt)"   # the pictures of a silent span are written, not empty
ok zero.json sound --range 1s-3s --force --json src/zero.wav
jq -e '.measured == false' zero.json > /dev/null
cp zero.json "$OUT/zero.json"

# --- refusals ------------------------------------------------------------------------------------------------------
refuse "$OUT/refuse-nosound-file.txt" 1 sound --range 1s-3s src/silent.mp4
refuse "$OUT/refuse-nosound-timeline.txt" 1 sound --range 1s-3s -p nosound.dalcy.yaml
refuse "$OUT/refuse-outside.txt" 1 sound --range 6s-10s src/humming.mp4
refuse "$OUT/refuse-short.txt" 1 sound --range 1s-1.2s src/humming.mp4
refuse "$OUT/refuse-long.txt" 1 sound --range 0s-130s src/humming.mp4
refuse "$OUT/refuse-top.txt" 1 sound --range 1s-3s --top 500 src/humming.mp4
refuse "$OUT/refuse-frames.txt" 1 sound --range 24f-96f src/humming.mp4
refuse "$OUT/refuse-norange.txt" 1 sound src/humming.mp4
# A refusal happens before ffmpeg runs, so it draws no picture. The four sounds that were drawn (pan, hum before, hum
# after, zero) hold two pictures each.
[ "$(find .dalcy/preview -name '*.png' | wc -l)" -eq 8 ] || { echo "unexpected pictures in .dalcy/preview" >&2; find .dalcy/preview -name '*.png' >&2; exit 1; }

# --- the cut to look at, and the exit statuses ---------------------------------------------------------------------
# The nine runs the page shows as refused exited 1. The other runs exited 0, which run's own return status enforced.
[ "$(grep -c '^1 ' "$OUT/exits.txt")" -eq 9 ] || { echo "want 9 runs that exit 1" >&2; cat "$OUT/exits.txt" >&2; exit 1; }
cat "$OUT/exits.txt"
