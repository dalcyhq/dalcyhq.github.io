set -euo pipefail
cd "$WORK"
run check | tee check.txt
cp check.txt "$OUT/check.txt"
run render --json > render.json
cp out.mp4 "$OUT/mix.mp4"
# The page says every check passes, so verify must exit 0; any other status stops the build.
run verify --json out.mp4 > verify.json
jq -r '.checks[] | "\(.status)  \(.name): \(.message)"' verify.json > "$OUT/verify.txt"
jq -r '.pass' verify.json > "$OUT/verify-pass.txt"
[ "$(cat "$OUT/verify-pass.txt")" = true ] || { echo "verify did not pass" >&2; exit 1; }
[ "$(grep -c '^pass  ' "$OUT/verify.txt")" -eq "$(grep -c . "$OUT/verify.txt")" ] && [ "$(grep -c . "$OUT/verify.txt")" -eq 10 ] || { echo "verify.txt does not hold ten passing checks" >&2; exit 1; }
# What the finished file measures, with ffmpeg's own meter.
ffmpeg -hide_banner -nostats -i out.mp4 -af ebur128=peak=true -f null - 2>&1 | awk '/Summary:/{s=1} s' > ebur.txt
awk '/I:/{print "integrated loudness " $2 " LUFS"} /Peak:/{print "true peak " $2 " dBFS"}' ebur.txt > "$OUT/measured.txt"
[ "$(grep -c '^integrated loudness -\?[0-9.]* LUFS$' "$OUT/measured.txt")" -eq 1 ] && [ "$(grep -c '^true peak -\?[0-9.]* dBFS$' "$OUT/measured.txt")" -eq 1 ] || { echo "measured.txt lacks the loudness or the peak" >&2; exit 1; }
cat "$OUT/measured.txt"
D=$(ffprobe -v error -show_entries format=duration -of csv=p=0 out.mp4)
# WebVTT for the speech, from the SRT dalcy wrote for the same cuts, plus one cue for the music.
python3 -I - captions.srt "$D" > "$OUT/captions.vtt" <<'PY'
import sys
D = float(sys.argv[2])
def sec(t):
    h, m, r = t.split(":"); s, ms = r.split(",")
    return int(h) * 3600 + int(m) * 60 + int(s) + int(ms) / 1000
def fmt(x):
    return f"{int(x // 60):02d}:{x % 60:06.3f}"
print("WEBVTT\n")
print(f"{fmt(0)} --> {fmt(D)}\n[soft elevator music plays under the speech and fades out at the end]\n")
for block in open(sys.argv[1], encoding="utf-8").read().strip().split("\n\n"):
    lines = block.split("\n")
    a, b = [sec(x) for x in lines[1].split(" --> ")]
    if a >= D:
        break
    print(f"{fmt(a)} --> {fmt(min(b, D))}\n" + "\n".join(lines[2:]) + "\n")
PY
sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "$OUT/captions.vtt"
ffmpeg -hide_banner -loglevel error -y -ss 3 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
