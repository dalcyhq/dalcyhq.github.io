# Compares a matte file with what a render did, at the frame numbers given (counted from 0), and prints one block per
# frame. A matte pixel is white above 200 and black below 40; the pixels between (the edge of a letter) are in neither
# count. A pixel "matches" a file when the luma of the render differs from that file's by no more than the limit.
#   python3 -I measure.py shape <matte> <lower> <upper> <render> <limit> <frame>...
#     lower and upper are renders of the two clips alone. The render should match upper where the matte is white and
#     lower where it is black.
#   python3 -I measure.py grade <matte> <plain> <render> <limit> <frame>...
#     plain is the clip with no effect. The render should match it where the matte is black, and be darker where it is white.
import subprocess, sys

W, H = 960, 400

def luma(path, n):
    raw = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", path, "-vf", f"select=eq(n\\,{n})",
                          "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "gray", "-"],
                         check=True, capture_output=True).stdout
    assert len(raw) == W * H, (path, n, len(raw))
    return raw

def mean(img, idx):
    return sum(img[i] for i in idx) / len(idx)

def matching(a, b, idx, limit):
    return sum(1 for i in idx if abs(a[i] - b[i]) <= limit)

mode = sys.argv[1]
if mode == "shape":
    matte, lower, upper, render, limit = sys.argv[2:5] + sys.argv[5:7]
    limit, frames = int(limit), [int(f) for f in sys.argv[7:]]
else:
    matte, plain, render, limit = sys.argv[2:5] + [sys.argv[5]]
    limit, frames = int(limit), [int(f) for f in sys.argv[6:]]
for n in frames:
    m = luma(matte, n)
    white = [i for i in range(W * H) if m[i] > 200]
    black = [i for i in range(W * H) if m[i] < 40]
    r = luma(render, n)
    xs = [i % W for i in white]
    print(f"frame {n}: matte white {len(white)} px between x {min(xs)} and x {max(xs)}, black {len(black)} px")
    if mode == "shape":
        lo, up = luma(lower, n), luma(upper, n)
        print(f"  white px within {limit} luma levels of the upper clip alone: {matching(r, up, white, limit)} of {len(white)}")
        print(f"  black px within {limit} luma levels of the lower clip alone: {matching(r, lo, black, limit)} of {len(black)}")
    else:
        p = luma(plain, n)
        print(f"  black px within {limit} luma levels of the clip with no effect: {matching(r, p, black, limit)} of {len(black)}")
        print(f"  mean luma over the white px: {mean(p, white):.1f} with no effect, {mean(r, white):.1f} with the grade")
