#!/usr/bin/env bash
# Generate per-episode thumbnails for the Marquee Roku channel.
#
# Run on any machine with ffmpeg while the Tape Machine drive is mounted
# (NOT possible while the drive is in the TV - Roku channels cannot write
# to USB and have no frame-extraction API).
#
#   tools/generate-episode-thumbs.sh "/Volumes/Seagate/Tape-Machine"
#
# Drops "<episode-basename>.jpg" beside each episode that lacks one.
# The channel prefers that sidecar art automatically on next launch
# (the catalog signature includes thumbnails, so the rescan republishes).
set -u
ROOT="${1:?usage: generate-episode-thumbs.sh /path/to/Tape-Machine}"
[ -d "$ROOT/TV" ] || { echo "no TV/ under $ROOT" >&2; exit 1; }

count=0
find "$ROOT/TV" -type f \( -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.m4v' \) -print0 |
while IFS= read -r -d '' f; do
  thumb="${f%.*}.jpg"
  [ -e "$thumb" ] && continue
  # 5 minutes in (past intros); fall back to 30s for short episodes
  if ! ffmpeg -nostdin -loglevel error -ss 300 -i "$f" -frames:v 1 \
       -vf "scale=480:-2" -q:v 4 "$thumb" 2>/dev/null || [ ! -s "$thumb" ]; then
    rm -f "$thumb"
    ffmpeg -nostdin -loglevel error -ss 30 -i "$f" -frames:v 1 \
       -vf "scale=480:-2" -q:v 4 "$thumb" || { rm -f "$thumb"; echo "FAILED: $f" >&2; continue; }
  fi
  count=$((count+1))
  echo "$count: ${thumb#$ROOT/}"
done
echo "done"
