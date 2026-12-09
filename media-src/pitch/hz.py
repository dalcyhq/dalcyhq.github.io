# Frequency of a pure tone: rising zero crossings per second, read from mono 16-bit little-endian samples on stdin.
# usage: hz.py RATE   (RATE is the sample rate of the samples; prints Hz with one decimal and exits 1 on no signal)
import array, sys
rate = int(sys.argv[1])
a = array.array("h")
a.frombytes(sys.stdin.buffer.read())
if len(a) < rate or max(map(abs, a)) < 1000:
    sys.exit("hz.py: no tone in the samples")
first = last = None
n = 0
for i in range(1, len(a)):
    if a[i - 1] < 0 <= a[i]:
        if first is None:
            first = i
        last = i
        n += 1
if n < 20:
    sys.exit("hz.py: too few crossings")
print("%.1f" % ((n - 1) * rate / (last - first)))
