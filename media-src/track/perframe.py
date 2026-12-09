import json, sys
pts = json.load(open(sys.argv[1]))["points"]
fps = 24
out = []
for i in range(int(sys.argv[2])):
    t = i / fps
    j = 0
    while j < len(pts) - 1 and pts[j + 1]["t"] <= t:
        j += 1
    a = pts[j]; b = pts[min(j + 1, len(pts) - 1)]
    u = 0 if b["t"] == a["t"] else min(1, max(0, (t - a["t"]) / (b["t"] - a["t"])))
    out.append({"t": round(t, 6), "x": round(a["x"] + (b["x"] - a["x"]) * u, 4), "y": round(a["y"] + (b["y"] - a["y"]) * u, 4)})
print(json.dumps({"points": out}))
