set -eu -o pipefail
cd "$WORK"
run check | tee check.txt
cp check.txt "$OUT/check.txt"
run graph > graph-seek.txt
run graph --full-decode > graph-full.txt
grep '^# clip' graph-seek.txt > "$OUT/note-seek.txt" || true
grep '^# clip' graph-full.txt > "$OUT/note-full.txt" || true
# The same clip rendered both ways with the same settings, then compared frame by frame and sample by sample.
run render --json > render-seek.json
cp out.mp4 seek.mp4
run render --full-decode --json > render-full.json
cp out.mp4 full.mp4
for k in seek full; do
  ffmpeg -hide_banner -loglevel error -i $k.mp4 -map 0:v -f framemd5 - | grep -v '^#' | cut -d, -f6 > $k.frames
  ffmpeg -hide_banner -loglevel error -i $k.mp4 -map 0:a -f md5 - > $k.audio
done
{ echo "frames: $(wc -l < seek.frames) seeked, $(wc -l < full.frames) full decode"
  echo "picture hashes identical: $(cmp -s seek.frames full.frames && echo yes || echo no)"
  echo "sound identical: $(cmp -s seek.audio full.audio && echo yes || echo no)"; } > "$OUT/identity.txt"
ffmpeg -hide_banner -loglevel error -y -i seek.mp4 -an -c:v copy -movflags +faststart "$OUT/clip.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 1.5 -i seek.mp4 -frames:v 1 -q:v 4 "$OUT/poster.jpg"

# Timing on a source that is long enough to matter: 30 minutes of ffmpeg's test pattern, 640x360 at 25 fps.
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "testsrc2=size=640x360:rate=25" -t 1800 -c:v libx264 -preset ultrafast -g 250 -pix_fmt yuv420p long30.mp4
cat > long.dalcy.yaml <<'YAML'
version: 1

output:
  file: long.mp4
  size: 640x360
  fps: 24
  video: {codec: h264, crf: 28, preset: ultrafast}

media:
  long: long30.mp4

tracks:
  - name: main
    kind: video
    clips:
      - {id: deep, media: long, in: 1740.25s, out: 1744s, seek: true}
YAML
secs() { local t0 t1; t0=$(date +%s.%N); "$@" > /dev/null || { echo "timed command failed: $*" >&2; exit 1; }; t1=$(date +%s.%N); echo "$t1 - $t0" | bc -l; }
cold=$(secs run render -p long.dalcy.yaml --json)
warm=$(for i in 1 2 3; do secs run render -p long.dalcy.yaml --json; done | sort -n | sed -n 2p)
full=$(for i in 1 2 3; do secs run render -p long.dalcy.yaml --full-decode --json; done | sort -n | sed -n 2p)
printf 'first seeked render, with the one-time seek check: %.1f s\nseeked render, median of 3 after that: %.1f s\nfull decode render, median of 3: %.1f s\n' "$cold" "$warm" "$full" > "$OUT/timing.txt"
run graph -p long.dalcy.yaml | grep '^# clip' > "$OUT/note-long.txt"
