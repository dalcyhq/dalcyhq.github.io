set -eu -o pipefail
cd "$WORK"
# media/seg.mp4 is 26 s of a 25-minute travel video, taken from 1:59. Cut 24 s of its narration, sound kept, from 2:00 on.
ffmpeg -hide_banner -loglevel error -y -ss 1 -t 24 -i media/seg.mp4 -c:v libx264 -crf 20 -preset fast -c:a aac -b:a 96k clip.mp4
for l in ja en; do
  f=$([ $l = ja ] && echo ja.vtt || echo en.srt)
  run captions import -p $l.dalcy.yaml --json $f > import-$l.json
  jq -r '"file: \(.file)\ncues: \(.cues)\nfirst cue starts: \(.from_s) s\nlast cue ends: \(.to_s) s"' import-$l.json > "$OUT/import-$l.txt"
  run check -p $l.dalcy.yaml | tee check-$l.txt
  cp check-$l.txt "$OUT/check-$l.txt"
  run render -p $l.dalcy.yaml --json > render-$l.json
  ffmpeg -hide_banner -loglevel error -y -i $l.mp4 -c copy "$OUT/$l.mp4"
  run verify -p $l.dalcy.yaml --json $l.mp4 > verify-$l.json
  jq -r '.checks[] | "\(.status)  \(.name): \(.message)"' verify-$l.json > "$OUT/verify-$l.txt"
  run still -p $l.dalcy.yaml --at 8s --json > still-$l.json
  cp "$(jq -r .output still-$l.json)" "$OUT/still-$l-8s.png"
done
ffmpeg -hide_banner -loglevel error -y -ss 8 -i ja.mp4 -frames:v 1 -q:v 4 "$OUT/poster.jpg"
# One WebVTT track per language, from the SRT that import wrote.
for l in ja en; do
python3 -I - captions-$l.srt > "$OUT/captions-$l.vtt" <<'PY'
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
sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "$OUT/captions-$l.vtt"
done
# A file that import refuses: WebVTT voice markup. Nothing is written.
cp captions-ja.srt before.srt
rc=0
run captions import -p ja.dalcy.yaml bad.vtt > refused.txt 2>&1 || rc=$?
[ "$rc" = 1 ] || { echo "expected exit 1 from the refused import, got $rc" >&2; exit 1; }
cmp captions-ja.srt before.srt || { echo "the refused import changed captions-ja.srt" >&2; exit 1; }
cp refused.txt "$OUT/refused.txt"
