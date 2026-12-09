"""Mean frame-to-frame motion of a clip, in pixels of the clip's own width.

Usage: python3 -I motion.py clip.mp4 WIDTH HEIGHT
Each frame is scaled to 480x200 gray. The picture's column and row brightness profiles are compared with the
previous frame's over shifts of -20 to 20 pixels (sum of absolute differences, parabola through the best three
for a fraction of a pixel). The shift of a frame pair is sqrt(dx^2 + dy^2); the result is the mean over all pairs,
scaled back to WIDTH. Printed as a number.
"""
import subprocess
import sys

clip, W, H = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
w, h = 480, 200
raw = subprocess.run(["ffmpeg", "-v", "error", "-i", clip, "-vf", f"scale={w}:{h},format=gray", "-f", "rawvideo", "-"],
                     capture_output=True, check=True).stdout
n = len(raw) // (w * h)
M = 20


def profiles(frame):
    cols = [0.0] * w
    rows = [0.0] * h
    for y in range(h):
        base = y * w
        r = 0
        for x in range(w):
            v = frame[base + x]
            cols[x] += v
            r += v
        rows[y] = r / w
    return [c / h for c in cols], rows


def shift(a, b):
    """How far b is moved from a, in samples."""
    n_ = len(a)
    best = []
    for s in range(-M, M + 1):
        lo, hi = max(0, s), min(n_, n_ + s)
        sad = sum(abs(b[i] - a[i - s]) for i in range(lo + M, hi - M)) / (hi - lo - 2 * M)
        best.append(sad)
    k = min(range(len(best)), key=best.__getitem__)
    frac = 0.0
    if 0 < k < len(best) - 1:
        d = best[k - 1] - 2 * best[k] + best[k + 1]
        if d > 0:
            frac = 0.5 * (best[k - 1] - best[k + 1]) / d
    return (k - M) + frac


prev = None
total = 0.0
pairs = 0
for i in range(n):
    p = profiles(raw[i * w * h:(i + 1) * w * h])
    if prev is not None:
        dx = shift(prev[0], p[0])
        dy = shift(prev[1], p[1])
        total += (dx * dx + dy * dy) ** 0.5
        pairs += 1
    prev = p
print(f"{total / pairs * (W / w):.2f}")
