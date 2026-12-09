# plane.py WIDTH HEIGHT ROW COLS: read one 8-bit plane (WIDTH*HEIGHT bytes) on stdin and print
# "min MIN max MAX row ROW: COL=VALUE ..." for the listed columns (comma separated).
import sys
w, h, row = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
cols = [int(c) for c in sys.argv[4].split(",")]
data = sys.stdin.buffer.read()
if len(data) != w * h:
    sys.exit("plane.py: read %d bytes, want %d" % (len(data), w * h))
print("min %d max %d row %d: %s" % (min(data), max(data), row, " ".join("%d=%d" % (c, data[row * w + c]) for c in cols)))
