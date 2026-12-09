#!/bin/bash
# Run the meter functions of media-src/audio-hum/make.sh against a stand-in ffmpeg and check that a broken meter stops
# the script and prints nothing: an ffmpeg that exits 8, one that prints a level and then exits 8, one that exits 0 and prints no level, and one that prints
# "-inf". A working stand-in must print its level.
root=$(cd "$(dirname "$0")/.." && pwd)
scratch=$(mktemp -d) || exit 1
trap 'rm -rf "$scratch"' EXIT
sed -n '/^# meters begin/,/^# meters end/p' "$root/media-src/audio-hum/make.sh" > "$scratch/meters.sh"
[ -s "$scratch/meters.sh" ] || { echo "FAIL: no meter functions found in make.sh"; exit 1; }
mkdir "$scratch/bin"
status=0
try() { # name, ffmpeg body, want (fail|ok)
  printf '#!/bin/bash\n%s\n' "$2" > "$scratch/bin/ffmpeg"; chmod +x "$scratch/bin/ffmpeg"
  out=$(PATH="$scratch/bin:$PATH" bash -c 'set -euo pipefail; . "$1"; a=$(level x.mp4); b=$(report x.mp4 s); echo "$a $b"' _ "$scratch/meters.sh" 2>/dev/null)
  rc=$?
  if [ "$3" = fail ] && { [ "$rc" -eq 0 ] || [ -n "$out" ]; }; then echo "FAIL: $1 exited $rc and printed '$out'"; status=1; fi
  if [ "$3" = ok ] && { [ "$rc" -ne 0 ] || [ -z "$out" ]; }; then echo "FAIL: $1 exited $rc and printed '$out'"; status=1; fi
}
try "ffmpeg exits 8" 'exit 8' fail
try "ffmpeg prints no level" 'echo nothing' fail
try "ffmpeg prints -inf" 'echo "[Parsed_astats_0 @ 0x1] RMS level dB: -inf"' fail
try "ffmpeg prints a level, then exits 8" 'echo "[Parsed_astats_0 @ 0x1] RMS level dB: -24.06"; exit 8' fail
try "ffmpeg prints a level" 'echo "[Parsed_astats_0 @ 0x1] RMS level dB: -24.06"' ok
[ "$status" -eq 0 ] && echo "meter tests ok"
exit "$status"
