set -eu
cd "$WORK"
# run: writes each dalcy command to commands.txt as it runs it, and the page shows that file.
: > "$OUT/commands.txt"
run() { echo "dalcy $*" >> "$OUT/commands.txt"; "$DALCY" "$@"; }
run check | tee check.txt
cp check.txt "$OUT/check.txt"
run render --json > render.json
cp out.mp4 "$OUT/mix.mp4"
run verify --json out.mp4 > verify.json || true
jq -r '.checks[] | "\(.status)  \(.name): \(.message)"' verify.json > "$OUT/verify.txt"
jq -r '.pass' verify.json > "$OUT/verify-pass.txt"
# What the finished file measures, with ffmpeg's own meter.
ffmpeg -hide_banner -nostats -i out.mp4 -af ebur128=peak=true -f null - 2>&1 | awk '/Summary:/{s=1} s' > ebur.txt
awk '/I:/{print "integrated loudness " $2 " LUFS"} /Peak:/{print "true peak " $2 " dBFS"}' ebur.txt > "$OUT/measured.txt"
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
