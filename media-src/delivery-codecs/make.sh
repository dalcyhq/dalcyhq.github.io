set -euo pipefail
cd "$WORK"
run check | tee check.txt
cp check.txt "$OUT/check.txt"
# One copy of the project per codec. Each copy changes only output.file, the video and audio codecs and the crf.
# The crf values differ between encoders (h265 28, av1 and vp9 40): a crf does not give the same quality or size across encoders.
mk() { # name file video-codec crf audio-codec
  sed -e "s|file: out.mp4|file: $2|" -e "s|video: {codec: h264, crf: 26}|video: {codec: $3, crf: $4}|" \
      -e "s|codec: aac|codec: $5|" edit.dalcy.yaml > "$1.dalcy.yaml"
}
mk h264 out.mp4 h264 26 aac
mk h265 h265.mp4 h265 28 aac
mk av1 av1.webm av1 40 opus
mk vp9 vp9.webm vp9 40 opus
mk mkv opus.mkv h264 26 opus
: > "$OUT/sizes.txt"
: > "$OUT/lines.txt"
for n in h264 h265 av1 vp9 mkv; do
  run render -p "$n.dalcy.yaml" --json > "render-$n.json"
  f=$(jq -r '.output | split("/") | last' "render-$n.json")
  echo "$f $(stat -c %s "$f") $(jq -r '.elapsed_s' "render-$n.json")" >> "$OUT/sizes.txt"
  {
    echo "$f"
    jq -r '.checks[] | select(.name == "format" or .name == "container" or .name == "codec_tag") | "\(.status)  \(.name): \(.message)"' "render-$n.json"
  } >> "$OUT/lines.txt"
done
# The same project, rendered in two parts and joined: H.265 parts join into an MP4 with the hvc1 tag.
sed -e 's|file: h265.mp4|file: h265-chunks.mp4|' h265.dalcy.yaml > h265-chunks.dalcy.yaml
run render -p h265-chunks.dalcy.yaml --chunks 2 --json > render-chunks.json
{
  echo "h265-chunks.mp4"
  jq -r '.checks[] | select(.name == "format" or .name == "container" or .name == "codec_tag") | "\(.status)  \(.name): \(.message)"' render-chunks.json
} > "$OUT/chunks-lines.txt"
echo "h265-chunks.mp4 $(stat -c %s h265-chunks.mp4)" > "$OUT/chunks-size.txt"
# The site copy: the vp9 file as dalcy wrote it, with the sound stream dropped (a copy, not a new encode).
ffmpeg -hide_banner -loglevel error -y -i vp9.webm -c:v copy -an "$OUT/cut.webm"
ffmpeg -hide_banner -loglevel error -y -ss 2 -i vp9.webm -frames:v 1 "$OUT/poster.jpg"
# The ffprobe view of each file: container, then the codec and tag of the video and the sound.
: > "$OUT/probe.txt"
for f in out.mp4 h265.mp4 av1.webm vp9.webm opus.mkv; do
  {
    echo "$f"
    ffprobe -v error -show_entries format=format_name:stream=codec_type,codec_name,codec_tag_string -of default=nw=1 "$f"
  } >> "$OUT/probe.txt"
done
# Projects the loader refuses. The page says exit code 1; any other status stops the build.
refuse() { # name sed-expression...
  local n=$1; shift
  sed "$@" edit.dalcy.yaml > "$n.dalcy.yaml"
  local status=0
  run check -p "$n.dalcy.yaml" > "$n.txt" 2>&1 || status=$?
  [ "$status" -eq 1 ] || { echo "check of $n.dalcy.yaml exited $status, want 1" >&2; exit 1; }
  cp "$n.txt" "$OUT/$n.txt"
}
refuse opus-44100 -e 's|size: 960x400|size: 960x400\n  audio_rate: 44100|' -e 's|codec: aac|codec: opus|'
refuse webm-h264 -e 's|file: out.mp4|file: out.webm|'
refuse h265-crf -e 's|video: {codec: h264, crf: 26}|video: {codec: h265, crf: 60}|'
# --chunks with av1 is refused before anything is encoded.
status=0
run render -p av1.dalcy.yaml --chunks 2 > chunks-av1.txt 2>&1 || status=$?
[ "$status" -eq 1 ] || { echo "av1 --chunks exited $status, want 1" >&2; exit 1; }
cp chunks-av1.txt "$OUT/chunks-av1.txt"
# verify on a file whose tag is not hvc1: the h265 render with its tag changed to hev1 (a copy of the stream).
ffmpeg -hide_banner -loglevel error -y -i h265.mp4 -c copy -tag:v hev1 hev1.mp4
cp h265.dalcy.yaml hev1.dalcy.yaml && sed -i 's|file: h265.mp4|file: hev1.mp4|' hev1.dalcy.yaml
status=0
run verify -p hev1.dalcy.yaml --json hev1.mp4 > verify-hev1.json || status=$?
echo "$status" > hev1-exit.txt
jq -r '.checks[] | select(.name == "codec_tag") | "\(.status)  \(.name): \(.message)"' verify-hev1.json > "$OUT/codec-tag-hev1.txt"
