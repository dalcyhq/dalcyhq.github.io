set -eu
cd "$WORK"
# The logo is an input picture: a transparent 960x400 frame with a label box in the upper right corner.
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "color=c=black@0:s=960x400:d=1,format=rgba,\
drawbox=x=800:y=30:w=130:h=50:c=black@0.55:t=fill:replace=1,\
drawtext=text=dalcy:fontfile=/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf:fontcolor=white:fontsize=36:x=865-tw/2:y=55-th/2" \
  -frames:v 1 logo.png
"$DALCY" check
"$DALCY" render --json > render.json
cp out.mp4 "$OUT/cut.mp4"
cp captions.vtt "$OUT/captions.vtt"
cp logo.png "$OUT/logo.png"
ffmpeg -hide_banner -loglevel error -y -ss 1.5 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
"$DALCY" measure out.mp4 | jq '{duration_s, frames, loudness}' > "$OUT/measure.json"
