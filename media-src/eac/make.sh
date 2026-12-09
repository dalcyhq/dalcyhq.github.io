set -eu
cd "$WORK"
# The home page's Editing as Code example: one definition, checked, rendered twice and verified, then run on a
# second shot with only its media line changed.
cp "$WORK/edit.dalcy.yaml" "$OUT/edit.dalcy.yaml.txt"
run check > "$OUT/check.txt"
run render > /dev/null
sha256sum out.mp4 | cut -d' ' -f1 > first.sha
run render > /dev/null
sha256sum out.mp4 | cut -d' ' -f1 > second.sha
# Two renders of the same file give the same bytes; the build stops if they do not.
cmp -s first.sha second.sha
echo "first render:  $(cat first.sha)" > "$OUT/same.txt"
echo "second render: $(cat second.sha)" >> "$OUT/same.txt"
run verify out.mp4 > "$OUT/verify.txt"
ffmpeg -hide_banner -loglevel error -y -ss 2 -i out.mp4 -frames:v 1 -q:v 4 "$OUT/ship.jpg"
# Reuse: the same definition with its one media line pointed at another shot. The diff is all that changes.
sed 's|footage: media/ship.mp4|footage: media/thom.mp4|' edit.dalcy.yaml > thom.dalcy.yaml
diff edit.dalcy.yaml thom.dalcy.yaml > "$OUT/reuse.diff" || test $? = 1
run check -p thom.dalcy.yaml > "$OUT/check-thom.txt"
run render -p thom.dalcy.yaml > /dev/null
ffmpeg -hide_banner -loglevel error -y -ss 2 -i out.mp4 -frames:v 1 -q:v 4 "$OUT/thom.jpg"
