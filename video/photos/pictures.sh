#!/bin/bash
# Makes the pictures in video/public again: a page made in the real app, looks and lettering from its own engine.
# The toys take Blender about half an hour, so they are made only when asked for: PHOTOS=1 video/photos/pictures.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
P="${PUBLIC:-video/public}" F="$P/film" work="${WORK:-build/film}"
mkdir -p "$P"/{photos,opening,closing,window,fonts} "$F" "$work"
P="$(cd "$P" && pwd)" F="$P/film" work="$(cd "$work" && pwd)"
scripts/build-app.sh debug >/dev/null
swift build --product artwork >/dev/null
art=.build/debug/artwork

if [ "${PHOTOS:-}" ]; then
  shoot() { /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python video/photos/shoot.py -- "$@" | grep -E "Error|Saved" || true; }
  shoot night "$P/photos/night.jpg" 2400 144 ratio=0.5 lens=39 aim=5.35 exposure=0.25
  shoot night "$P/photos/lit.jpg" 2560 144 lit=1 exposure=0.25
  shoot lamp "$P/photos/lamp.jpg" 2100 160 ratio=0.6667
  shoot startled "$P/photos/startled.jpg" 2100 160 ratio=0.6667
  shoot door "$P/photos/door.jpg" 2400 144 ratio=0.5 lens=38.5 aim=3.5
  shoot solo "$P/photos/cat.jpg" 1500 128 who=cat ratio=1
  shoot solo "$P/photos/robot.jpg" 1500 128 who=robot ratio=1
  shoot opening "$P/opening/#.jpg" 1920 80 frames=0-58 exposure=0.25
fi

# The page, made step by step in the app: cut, dropped, scripted, lettered, one noise pulled larger.
video/photos/session.sh "$work"
cp "$work/1-blank.png" "$P/window/blank.png"
cp "$work/10-lettered.png" "$P/window/lettered.png"

# What the app's engine makes of it.
$art film page "$work/final.suddenly" "$F" "$work/lettered.suddenly"
$art film cuts "$work"/cut{0,1,2,3}.suddenly "$F/cuts.json"
$art film words "$F"
$art film plate "$P/photos/lit.jpg" lit "$F" ink
$art film sticker "$P/photos/cat.jpg" cat "$F" ink
$art film sticker "$P/photos/robot.jpg" robot "$F" ink
$art film cover "$P/photos/startled.jpg" "$F"
for look in original ink newsprint pop noir manga; do ffmpeg -v error -y -i "$F/close-$look.jpg" -vf "crop=1500:1000:560:260,scale=450:300" -q:v 3 "$F/tile-$look.jpg"; done
$art icon "$work/icon.iconset" && cp "$work/icon.iconset/icon_512x512@2x.png" "$F/icon.png"
cp Sources/ComicCore/Resources/Fonts/Suddenly*.ttf "$P/fonts/"

# The robot reads that cover, so his scene comes last.
[ -z "${PHOTOS:-}" ] || shoot reading "$P/closing/#.jpg" 1920 72 frames=0-47 cover="$F/cover.jpg"
rm -f "$F"/{page,close}-original.jpg "$F/whole-noir.jpg" # not in the film
