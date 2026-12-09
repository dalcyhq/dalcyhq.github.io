set -eu
cd "$WORK"
run check -p cut.dalcy.yaml
run export otio -p cut.dalcy.yaml --json > export-cut.json
# A table of the tracks in the written file, made from the file itself.
jq -r '.tracks.children[] | .name as $t | .kind as $k | .children[] | select(.OTIO_SCHEMA != "Transition.1")
  | "\($k)\t\($t)\t\(.OTIO_SCHEMA)\t\(.name)\t\(.source_range.start_time.value // "-")\t\(.source_range.duration.value // "-")"' cut.otio \
  | column -t -s "$(printf '\t')" > "$OUT/cut-items.txt"
jq -r '"\(.OTIO_SCHEMA) name=\(.name) revision=\(.metadata.dalcy.revision[0:12])... size=\(.metadata.dalcy.size)"' cut.otio > "$OUT/cut-timeline.txt"
jq -c '{tracks, clips, transitions, warnings: (.warnings | length)}' export-cut.json > "$OUT/cut-counts.txt"
# Writing the same file again is refused; --force replaces it because dalcy wrote it.
run export otio -p cut.dalcy.yaml > again.txt 2>&1 || true
sed "s#$WORK/##" again.txt > "$OUT/again.txt"
run export otio -p cut.dalcy.yaml --force --json > /dev/null
# Transitions and a color grade: the file keeps them as metadata and says so.
run export otio -p blend.dalcy.yaml --json > export-blend.json
jq -r '.warnings[]' export-blend.json > "$OUT/blend-warnings.txt"
jq -r '.tracks.children[0].children[] | "\(.OTIO_SCHEMA) \(.name) \(.transition_type // "")"' blend.otio | sed "s/ *$//" > "$OUT/blend-items.txt"
jq -c '{tracks, clips, transitions, warnings: (.warnings | length)}' export-blend.json > "$OUT/blend-counts.txt"
run sheet -p cut.dalcy.yaml --json > sheet.json
ffmpeg -hide_banner -loglevel error -y -i "$(jq -r .output sheet.json)" -vf scale=1280:-1 "$OUT/sheet.png"
ffmpeg -hide_banner -loglevel error -y -i "$OUT/sheet.png" -vf "scale=960:400:force_original_aspect_ratio=increase,crop=960:400" -q:v 4 "$OUT/poster.jpg"
