"""Print the mean brightness of columns 98 to 103 of two stills of the same frame: with the window, and without it."""
import subprocess, sys

def means(png):
    raw = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", png, "-vf", "format=gray",
                          "-f", "rawvideo", "-"], check=True, capture_output=True).stdout
    assert len(raw) == 960 * 400, len(raw)
    return [sum(raw[y * 960 + c] for y in range(400)) / 400 for c in range(98, 104)]

graded, plain = means(sys.argv[1]), means(sys.argv[2])
print("column", *range(98, 104), sep="\t")
print("with the window", *("%.1f" % v for v in graded), sep="\t")
print("without it", *("%.1f" % v for v in plain), sep="\t")
