set -euo pipefail
cd "$WORK"
# Every dalcy run below stops the build on a nonzero exit status, and every text file a page quotes is checked to be
# non-empty before it is copied. A run that is meant to end with another status goes through expect, which wants that
# exact status and a phrase of the diagnostic, so another message cannot stand in for the one the page names.
nonempty() { [ -s "$1" ] || { echo "$1 is empty" >&2; exit 1; }; }
expect() { # status file phrase command...
  local want=$1 file=$2 phrase=$3; shift 3
  local status=0
  "$@" > "$file" 2>&1 || status=$?
  [ "$status" -eq "$want" ] || { echo "$* exited $status, want $want" >&2; exit 1; }
  nonempty "$file"
  grep -qF -- "$phrase" "$file" || { echo "$file lacks: $phrase" >&2; exit 1; }
}
variant() { # name sed-expression: bar.dalcy.yaml with one change, which must change it
  sed -e "$2" bar.dalcy.yaml > "$1.dalcy.yaml"
  cmp -s bar.dalcy.yaml "$1.dalcy.yaml" && { echo "$1.dalcy.yaml equals bar.dalcy.yaml" >&2; exit 1; }
  return 0
}
run check -p bar.dalcy.yaml > check.txt
nonempty check.txt
cp check.txt "$OUT/check.txt"
run render -p bar.dalcy.yaml --json > render.json
nonempty render.json
ffmpeg -hide_banner -loglevel error -y -i bar.mp4 -c copy -an "$OUT/cut.mp4"   # the site copy has no sound track
nonempty "$OUT/cut.mp4"
ffmpeg -hide_banner -loglevel error -y -ss 1 -i bar.mp4 -frames:v 1 -q:v 4 "$OUT/poster.jpg"
nonempty "$OUT/poster.jpg"
still() { # name time
  run still --at "$2" -p bar.dalcy.yaml --json > "still-$1.json"
  nonempty "still-$1.json"
  cp "$(jq -er .output "still-$1.json")" "$OUT/$1.png"
  nonempty "$OUT/$1.png"
}
still narrow 1s
still wide 3s
# Two refusals and two warnings. Each variant changes the one thing the page names.
variant barbox 's|bar: {color: "#101080C0", height: 90, width: 600, padding: 28}|&\n          box: {color: "#000000A0"}|'
expect 1 barbox-check.txt "a title takes a \`box\` or a \`bar\`, not both" run check -p barbox.dalcy.yaml
cp barbox-check.txt "$OUT/barbox-check.txt"
variant noheight 's|height: 90, width: 600|width: 600|'
expect 1 noheight-check.txt "bar height is in pixels" run check -p noheight.dalcy.yaml
cp noheight-check.txt "$OUT/noheight-check.txt"
variant fit '0,/margin: 32/s//margin: 340/'
expect 0 fit-check.txt "the bar does not fit the picture with this margin" run check -p fit.dalcy.yaml
cp fit-check.txt "$OUT/fit-check.txt"
variant short 's|height: 90, width: 600|height: 30, width: 600|'
expect 0 short-check.txt "the bar is shorter than the" run check -p short.dalcy.yaml
cp short-check.txt "$OUT/short-check.txt"
