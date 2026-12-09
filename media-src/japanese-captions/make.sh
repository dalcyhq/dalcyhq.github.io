set -eu
cd "$WORK"
# run: writes each dalcy command to commands.txt as it runs it, and the page shows that file.
: > "$OUT/commands.txt"
run() { echo "dalcy $*" >> "$OUT/commands.txt"; "$DALCY" "$@"; }
run check | tee check.txt
cp check.txt "$OUT/check.txt"
run render --json > render.json
cp out.mp4 "$OUT/ja.mp4"
run verify --json out.mp4 > verify.json || true
jq -r '.checks[] | "\(.status)  \(.name): \(.message)"' verify.json > "$OUT/verify.txt"
run still --at 11s --json > still.json
cp "$(jq -r .output still.json)" "$OUT/still-11s.png"
ffmpeg -hide_banner -loglevel error -y -ss 11 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
# WebVTT of the same lines, for the video's caption track.
python3 -I - captions.srt > "$OUT/captions.vtt" <<'PY'
import sys
def sec(t):
    h, m, r = t.split(":"); s, ms = r.split(",")
    return int(h) * 3600 + int(m) * 60 + int(s) + int(ms) / 1000
def fmt(x):
    return f"{int(x // 60):02d}:{x % 60:06.3f}"
print("WEBVTT\n")
for block in open(sys.argv[1], encoding="utf-8").read().strip().split("\n\n"):
    lines = block.split("\n")
    a, b = [sec(x) for x in lines[1].split(" --> ")]
    print(f"{fmt(a)} --> {fmt(b)}\n" + "\n".join(lines[2:]) + "\n")
PY
sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "$OUT/captions.vtt"
