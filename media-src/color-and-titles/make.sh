set -eu
cd "$WORK"
"$DALCY" check | tee check.txt
"$DALCY" render --json > render.json
ffmpeg -hide_banner -loglevel error -y -i out.mp4 -c copy -an "$OUT/cut.mp4"   # the site copy has no sound track
cp check.txt "$OUT/check.txt"
ffmpeg -hide_banner -loglevel error -y -ss 1.5 -i out.mp4 -frames:v 1 "$OUT/poster.jpg"
# The same project with its three grading effects removed, for the "before" stills.
sed -E '/^        effects: \[/d' edit.dalcy.yaml > plain.dalcy.yaml
still() { # name time project
  "$DALCY" still --at "$2" -p "$3" --json > s.json
  cp "$(jq -r .output s.json)" "$OUT/$1.png"
}
still ship-graded 1s edit.dalcy.yaml
still ship-plain 1s plain.dalcy.yaml
still celia-graded 4s edit.dalcy.yaml
still celia-plain 4s plain.dalcy.yaml
still thom-graded 7s edit.dalcy.yaml
still thom-plain 7s plain.dalcy.yaml
"$DALCY" scope --at 7s --json > sc.json
cp "$(jq -r .waveform sc.json)" "$OUT/thom-waveform.png"
