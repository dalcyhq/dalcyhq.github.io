set -eu
cd "$WORK"
"$DALCY" check -p ramp.dalcy.yaml | tee check.txt
cp check.txt "$OUT/check.txt"
"$DALCY" render -p ramp.dalcy.yaml --json > render.json
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy -an "$OUT/ramp.mp4"   # the site copy has no sound track
ffmpeg -hide_banner -loglevel error -y -ss 0.5 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
# Frame identity: the ramp project and the same project at constant speed 1, both rendered lossless.
for n in ramp base; do
  case $n in
    ramp) sed -E 's/crf: 26, preset: slow/crf: 0, preset: ultrafast/; s/out.mp4/ramp-l.mp4/' ramp.dalcy.yaml > ramp-l.dalcy.yaml ;;
    base) sed -E 's/crf: 26, preset: slow/crf: 0, preset: ultrafast/; s/out.mp4/base-l.mp4/; /^        speed:/,$d' ramp.dalcy.yaml > base-l.dalcy.yaml ;;
  esac
  "$DALCY" render -p $n-l.dalcy.yaml --json > r-$n.json
  ffmpeg -hide_banner -loglevel error -y -i $n-l.mp4 -map 0:v -f framemd5 - | grep -v '^#' | awk -F, '{gsub(/ /,"",$6); print $6}' > md5-$n.txt
done
python3 -I - <<'PY' > "$OUT/identity.txt"
from fractions import Fraction as F
r = open("md5-ramp.txt").read().split()
b = open("md5-base.txt").read().split()
assert len(b) == 144, len(b)
def src(j):   # P(j): the speed rises from 1 to 4 over frames 0 to 48, then stays at 4
    p = F(j) + F(3 * j * j, 96) if j <= 48 else F(48) + F(3 * 48 * 48, 96) + 4 * (j - 48)
    return int(p // 1)
want = [src(j) for j in range(len(r))]
assert want[-1] < 144 and src(len(r)) >= 144, (len(r), want[-1], src(len(r)))
for j, w in enumerate(want):
    assert r[j] == b[w], f"frame {j}"
print(f"the ramp clip has {len(r)} frames and the source range has 144")
print(f"all {len(r)} frames match the source frame floor(P(j)), where P(j) = j + 3j^2/96 up to frame 48 and 4 per frame after it")
print("source frames shown by output frames 0-9:", want[:10])
print("source frames shown by output frames 44-53:", want[44:54])
PY
cat "$OUT/identity.txt"
