set -eu
cd "$WORK"
# The Tears of Steel shot "celia" is locked off, so the shake is added here: the picture is scaled up 10% and a 960x400
# window moves over it by about 8 to 18 pixels at 2 to 7 Hz. This is not dalcy; it only makes the footage shaky.
ffmpeg -hide_banner -loglevel error -y -i "$SRC/celia.mp4" -an -vf "scale=1056:440,\
crop=960:400:x='48+9*sin(2*PI*2.3*t)+6*sin(2*PI*5.1*t+1)+3*sin(2*PI*7.3*t+2)':\
y='20+7*sin(2*PI*3.1*t+0.5)+5*sin(2*PI*6.7*t+3)',fps=24" \
  -c:v libx264 -crf 14 -preset slow -pix_fmt yuv420p -g 24 shaky.mp4
"$DALCY" check -p before.dalcy.yaml | tee check-before.txt
"$DALCY" check -p after.dalcy.yaml | tee check-after.txt
"$DALCY" render -p before.dalcy.yaml --json > render-before.json
"$DALCY" render -p after.dalcy.yaml --json > render-after.json
# Motion of the whole picture from frame to frame, measured on the finished clips (see motion.py).
BEFORE=$(python3 -I motion.py before.mp4 960 400)
AFTER=$(python3 -I motion.py after.mp4 960 400)
jq -n --arg b "$BEFORE" --arg a "$AFTER" '{before_px: ($b|tonumber), after_px: ($a|tonumber)}' > "$OUT/motion.json"
ffmpeg -hide_banner -loglevel error -y -i before.mp4 -i after.mp4 -filter_complex \
  "[0:v]scale=640:-2[l];[1:v]scale=640:-2[r];[l][r]hstack" -c:v libx264 -crf 26 -preset slow -an -movflags +faststart "$OUT/compare.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 2 -i "$OUT/compare.mp4" -frames:v 1 "$OUT/poster.jpg"
cp check-after.txt "$OUT/check.txt"
