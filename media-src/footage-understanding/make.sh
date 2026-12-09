set -eu
cd "$WORK"
# SRC for this page is the folder holding interview.mp4 (see tools/render-media.sh).
"$DALCY" silence --noise -30 --min 0.25 --json media/interview.mp4 > silence.json
"$DALCY" scenes --json media/interview.mp4 > scenes.json
jq '[.silence[] | [(.from*100|round/100), (.to*100|round/100)]]' -c silence.json > "$OUT/silence.json"
jq '[.scenes[] | {at: (.at*100|round/100), score}]' -c scenes.json > "$OUT/scenes.json"
"$DALCY" check | tee "$OUT/check.txt"
"$DALCY" render --range 0s-12s --json > range.json
ffmpeg -hide_banner -loglevel error -y -i "$(jq -r .output range.json)" -c:v libx264 -crf 28 -preset slow -c:a aac -b:a 64k -movflags +faststart "$OUT/cut.mp4"
# WebVTT for the 12 s excerpt: the cues that start before 12 s, with the last one ending no later than 12 s.
python3 -I - captions.srt > "$OUT/captions.vtt" <<'PY'
import re, sys
def sec(t):
    h, m, r = t.split(":"); s, ms = r.split(",")
    return int(h) * 3600 + int(m) * 60 + int(s) + int(ms) / 1000
def fmt(x):
    return f"{int(x // 60):02d}:{x % 60:06.3f}"
print("WEBVTT\n")
for block in open(sys.argv[1], encoding="utf-8").read().strip().split("\n\n"):
    lines = block.split("\n")
    a, b = [sec(x) for x in lines[1].split(" --> ")]
    if a >= 12:
        break
    print(f"{fmt(a)} --> {fmt(min(b, 12))}\n" + "\n".join(lines[2:]) + "\n")
PY
sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "$OUT/captions.vtt"
"$DALCY" still --at 2s --json > s.json
cp "$(jq -r .output s.json)" "$OUT/still-2s.png"
ffmpeg -hide_banner -loglevel error -y -ss 2 -i "$OUT/cut.mp4" -frames:v 1 "$OUT/poster.jpg"
head -15 captions.srt | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' > "$OUT/captions-head.srt.txt"
