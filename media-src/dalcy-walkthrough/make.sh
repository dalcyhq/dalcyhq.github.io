set -eu
# Re-render the viewing copy from the downloadable delivery project. The chapter screenshots and excerpts are
# captures of the actual dalcy-ui sessions. The captures are retained as media because a new chat can reply differently.
site=$(dirname "$WORK")
published="$site/media/dalcy-walkthrough"
cd "$WORK"
mkdir -p canal-relay "$OUT/export"
python3 - "$published" "$OUT/export" <<'PY'
from pathlib import Path, PurePosixPath
from shutil import copyfile
import sys
from zipfile import ZipFile

media, output = (Path(value) for value in sys.argv[1:])
project = Path("canal-relay")
with ZipFile(media / "export/12-export-project.zip") as archive:
    for name in archive.namelist():
        path = PurePosixPath(name)
        if path.is_absolute() or ".." in path.parts:
            raise SystemExit("The delivery checkpoint has an unexpected member path.")
    archive.extractall(project)

for directory, files in (
    ("source", ("ship.mp4", "canal.mp4", "face.mp4")),
    ("voice", ("dispatch-raw.wav", "radio.wav")),
    ("layers", ("dispatch-green.mp4", "dispatch-dark.mp4", "dispatch-green.png")),
):
    for name in files:
        copyfile(media / directory / name, project / name)

srt = (project / "dispatch-synced.srt").read_text()
cues = ["00:00:00.000 --> 00:00:00.333\n[Brief radio static]"]
for entry in srt.strip().split("\n\n"):
    _, time, *caption = entry.splitlines()
    cues.append(time.replace(",", ".") + "\n" + "\n".join(caption))
(output / "canal-relay.vtt").write_text("WEBVTT\n\n" + "\n\n".join(cues) + "\n")
PY
cd canal-relay
run check --json
run render -o canal-relay.mp4 --json
run verify --json canal-relay.mp4
ffmpeg -nostdin -hide_banner -loglevel error -y -i canal-relay.mp4 \
  -map 0:v:0 -map 0:a:0 -vf scale=640:-2 -c:v libx264 -threads 2 -preset fast -crf 25 \
  -c:a aac -b:a 96k -movflags +faststart "$OUT/export/canal-relay.mp4"
ffmpeg -nostdin -hide_banner -loglevel error -y -ss 1 -i "$OUT/export/canal-relay.mp4" \
  -frames:v 1 -c:v libwebp -quality 82 "$OUT/export/canal-relay-poster.webp"
