set -eu
cd "$WORK"
# The home page hero: the three-cut project, checked, and its contact sheet.
run check > "$OUT/check.txt"
run sheet --json > sheet.json
ffmpeg -hide_banner -loglevel error -y -i "$(jq -r .output sheet.json)" -vf scale=960:-1 -q:v 4 "$OUT/sheet.jpg"
# JPEG copies of the PNG stills that the home and features pages show as card pictures. The PNGs stay on their
# own pages; these copies are lighter.
mkdir -p "$OUT/cards"
for card in color-and-titles/ship-graded keyframes/title-1.25s masks/both-1s transitions/dissolve-2.75s; do
  ffmpeg -hide_banner -loglevel error -y -i "$OUT/../$card.png" -q:v 4 "$OUT/cards/${card%%/*}.jpg"
done
