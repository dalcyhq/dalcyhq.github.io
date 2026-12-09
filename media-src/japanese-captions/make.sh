set -eu
cd "$WORK"
# media/seg.mp4 is 26 s of a 25-minute travel video, taken from 1:59. Cut 24 s of its narration, with the sound, from 2:00 on.
ffmpeg -hide_banner -loglevel error -y -ss 1 -t 24 -i media/seg.mp4 -c:v libx264 -crf 20 -preset fast -c:a aac -b:a 96k clip.mp4
# whisper.cpp models live outside the project; the project folder gets a link so the command names the model plainly.
ln -s "$HOME/.local/share/whisper.cpp/models/ggml-small.bin" ggml-small.bin
run transcribe --model ggml-small.bin --language ja clip.mp4 > transcribe.json
run captions --model ggml-small.bin --json > captions.json
cp captions.srt "$OUT/captions.srt"
run check | tee check.txt
cp check.txt "$OUT/check.txt"
run render --json > render.json
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy "$OUT/speech.mp4"
run verify --json out.mp4 > verify.json || true
jq -r '.checks[] | "\(.status)  \(.name): \(.message)"' verify.json > "$OUT/verify.txt"
run still --at 8s --json > still.json
cp "$(jq -r .output still.json)" "$OUT/still-8s.png"
ffmpeg -hide_banner -loglevel error -y -ss 8 -i out.mp4 -frames:v 1 -q:v 4 "$OUT/poster.jpg"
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
