#!/bin/bash
# Makes the web versions of the film from video/out/suddenly.mp4 (render that first: npm run render in video/).
# AV1 for most browsers, HEVC for Safari on Macs that cannot play AV1. Takes about two minutes.
set -euo pipefail
cd "$(dirname "$0")/../.."
from=video/out/suddenly.mp4 to=site/public/film
mkdir -p "$to"
rest=(-c:a aac -b:a 128k -movflags +faststart)
SVT_LOG=1 ffmpeg -v error -y -i "$from" -vf fps=30 -c:v libsvtav1 -preset 5 -crf 50 -pix_fmt yuv420p10le -svtav1-params tune=0 "${rest[@]}" "$to/suddenly-av1.mp4" & a=$!
ffmpeg -v error -y -i "$from" -vf fps=30 -c:v libx265 -preset medium -crf 32 -tag:v hvc1 -pix_fmt yuv420p -x265-params log-level=error "${rest[@]}" "$to/suddenly-hevc.mp4" & b=$!
trap 'kill $a $b 2>/dev/null || true' EXIT
wait $a; wait $b
for f in "$to"/*.mp4; do echo "$f $(($(stat -f %z "$f") / 100000))e-1 MB $(ffprobe -v error -select_streams v -show_entries stream=codec_tag_string,profile,level -of csv=p=0 "$f")"; done
