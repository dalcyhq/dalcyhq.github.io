set -eu
cd "$WORK"
"$DALCY" check | tee check.txt
cp check.txt "$OUT/check.txt"
"$DALCY" render --json > render.json
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy -an "$OUT/speed.mp4"   # the site copy has no sound track
ffmpeg -hide_banner -loglevel error -y -ss 1 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
# Frame identity, checked on a lossless render of the same project.
"$DALCY" render -p lossless.dalcy.yaml --json > render-lossless.json
ffmpeg -hide_banner -loglevel error -y -i lossless.mp4 -map 0:v -f framemd5 - | grep -v '^#' | awk -F, '{gsub(/ /,"",$6); print $6}' > md5.txt
python3 -I - <<'PY' > "$OUT/identity.txt"
h = open("md5.txt").read().split()
assert len(h) == 48 + 96 + 24, len(h)
a, b, c = h[:48], h[48:144], h[144:]
for j in range(96):
    assert b[j] == a[j // 2], f"slow frame {j}"
for j in range(24):
    assert c[j] == a[2 * j], f"fast frame {j}"
print("slow: output frame j shows source frame floor(j/2) for all 96 frames")
print("fast: output frame j shows source frame 2j for all 24 frames")
print("slow frames 0-5 are source frames", [j // 2 for j in range(6)])
print("fast frames 0-5 are source frames", [2 * j for j in range(6)])
PY
cat "$OUT/identity.txt"
