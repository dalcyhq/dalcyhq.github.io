# Reads the stills of the followed project and of the same project with the window's exposure at 0, and prints where the
# window and the label are, next to where the track file puts them. Run as: python3 -I measure.py head.track.json
import json, subprocess, sys

FPS = 24
pts = json.load(open(sys.argv[1]))["points"]

def point(frame):
    t = frame / FPS
    j = 0
    while j < len(pts) - 1 and pts[j + 1]["t"] <= t:
        j += 1
    a, b = pts[j], pts[min(j + 1, len(pts) - 1)]
    u = 0 if b["t"] == a["t"] else min(1, max(0, (t - a["t"]) / (b["t"] - a["t"])))
    return a["x"] + (b["x"] - a["x"]) * u, a["y"] + (b["y"] - a["y"]) * u

W, H = 960, 400

def load(png):
    raw = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", png, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                         check=True, capture_output=True).stdout
    assert len(raw) == W * H * 3, len(raw)
    return [tuple(raw[(y * W + x) * 3:(y * W + x) * 3 + 3]) for y in range(H) for x in range(W)]

def bbox(pred, img):
    xs, ys = [], []
    for y in range(H):
        for x in range(W):
            if pred(img[y * W + x], x, y):
                xs.append(x); ys.append(y)
    if not xs:
        sys.exit("no pixel matched")
    return min(xs), min(ys), max(xs), max(ys)

def magenta(p, x, y):
    return p[0] > 200 and p[1] < 60 and p[2] > 200

print("time\tframe\ttrack point\twindow centre (changed pixels)\tlabel centre\tlabel shift\ttrack shift")
first_label = None
first_point = None
for name, at in [("0", 0.0), ("1", 1.0), ("2", 2.0), ("29", 2.9)]:
    frame = int(at * FPS)
    on = load(f"follow-{name}.png")
    off = load(f"base-{name}.png")
    wx0, wy0, wx1, wy1 = bbox(lambda p, x, y: not magenta(p, x, y) and not magenta(off[y * W + x], x, y)
                              and max(abs(p[i] - off[y * W + x][i]) for i in range(3)) >= 4, on)
    lx0, ly0, lx1, ly1 = bbox(magenta, on)
    px_, py_ = point(frame)
    lc = ((lx0 + lx1) / 2, (ly0 + ly1) / 2)
    if first_label is None:
        first_label, first_point = lc, (px_, py_)
    print(f"{at}s\t{frame}\t({px_:.1f}, {py_:.1f})\t({(wx0 + wx1) / 2:.1f}, {(wy0 + wy1) / 2:.1f})"
          f" box {wx0},{wy0}-{wx1},{wy1}\t({lc[0]:.1f}, {lc[1]:.1f})"
          f"\t({lc[0] - first_label[0]:+.1f}, {lc[1] - first_label[1]:+.1f})"
          f"\t({px_ - first_point[0]:+.1f}, {py_ - first_point[1]:+.1f})")
