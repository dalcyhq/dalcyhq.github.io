#!/bin/bash
# Run the meter functions of media-src/audio-hum/make.sh against a stand-in ffmpeg and check that a broken meter stops
# the script and prints nothing: an ffmpeg that exits 8, one that prints a level and then exits 8, one that exits 0 and prints no level, and one that prints
# "-inf". A working stand-in must print its level.
root=$(cd "$(dirname "$0")/.." && pwd)
scratch=$(mktemp -d) || exit 1
trap 'rm -rf -- "${scratch:?}"' EXIT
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
# media-src/audio-pan/make.sh: row must stop the script and write no line when the meter fails, and must print a
# complete line when it works. Like the build, the test calls row as a command of its own and redirects it to a file.
sed -n '/^# meters begin/,/^# meters end/p' "$root/media-src/audio-pan/make.sh" > "$scratch/pan-meters.sh"
[ -s "$scratch/pan-meters.sh" ] || { echo "FAIL: no meter functions found in audio-pan/make.sh"; exit 1; }
two='echo "[Parsed_astats_0 @ 0x1] Channel: 1"; echo "[Parsed_astats_0 @ 0x1] RMS level dB: -15.87"; echo "[Parsed_astats_0 @ 0x1] Channel: 2"; echo "[Parsed_astats_0 @ 0x1] RMS level dB: -inf"'
try_row() { # name, ffmpeg body, want (fail|ok)
  printf '#!/bin/bash\n%s\n' "$2" > "$scratch/bin/ffmpeg"; chmod +x "$scratch/bin/ffmpeg"
  rm -f "$scratch/row.txt"
  PATH="$scratch/bin:$PATH" bash -c 'set -euo pipefail; . "$1"; row "a label" x.mp4 0 1 > "$2"; echo reached-next-command > "$2.next"' _ "$scratch/pan-meters.sh" "$scratch/row.txt" 2>/dev/null
  rc=$?
  out=$(cat "$scratch/row.txt" 2>/dev/null)
  if [ "$3" = fail ] && { [ "$rc" -eq 0 ] || [ -n "$out" ] || [ -e "$scratch/row.txt.next" ]; }; then echo "FAIL: row, $1, exited $rc and wrote '$out'"; status=1; fi
  if [ "$3" = ok ] && { [ "$rc" -ne 0 ] || [ "$out" != "a label                  left -15.9 dB  right -inf dB" ]; }; then echo "FAIL: row, $1, exited $rc and wrote '$out'"; status=1; fi
  rm -f "$scratch/row.txt.next"
}
try_row "ffmpeg exits 8" 'exit 8' fail
try_row "ffmpeg prints no level" 'echo nothing' fail
try_row "ffmpeg prints one level" 'echo "[Parsed_astats_0 @ 0x1] RMS level dB: -24.06"' fail
try_row "ffmpeg prints two levels, then exits 8" "$two; exit 8" fail
try_row "ffmpeg prints two levels" "$two" ok
[ "$status" -eq 0 ] && echo "meter tests ok"
exit "$status"
