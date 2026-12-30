#!/bin/bash
# Lets the app itself make the example comics: its command-line tool gets photos and a script, and lays out, inks and letters the page.
# Usage: site/art/comics.sh <folder with toys.sh's photos> <folder for the comics>
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p "$2"; toys="$(cd "$1" && pwd)"; out="$(cd "$2" && pwd)"; film=video/public/photos; app=.build/debug/suddenly-cli
swift build --product suddenly-cli 2>&1 | tail -1
page() { # name, scale, then what the tool takes
  local name=$1 scale=$2; shift 2
  "$app" make "$@" --script "site/art/comics/$name.txt" -o "$out/$name.suddenly" >/dev/null 2>&1
  "$app" export "$out/$name.suddenly" --scale "$scale" -o "$out/$name.png" 2>/dev/null
}
page holiday 3 "$toys"/beach.jpg "$toys"/beach-robot.jpg "$toys"/beach-cat.jpg --size "Comic book" --look ink --layout "Big opening" &
page birthday 3 "$toys/cake.jpg" --size "Square post" --look pop --layout Splash &
page strip 2.4 "$toys"/bowl.jpg "$toys"/bowl-robot.jpg "$toys"/bowl-cat.jpg --size "Newspaper strip" --look manga --layout "Gag strip" &
page homework 2.6 $film/lit.jpg $film/lamp.jpg $film/startled.jpg --size A4 --look newsprint --layout "Three tiers" &
page space 3 "$toys"/space.jpg "$toys"/space-cat.jpg --size "Portrait post" --look ink --layout Slash &
page storyboard 2.4 $film/night.jpg $film/lamp.jpg $film/startled.jpg $film/door.jpg "$toys"/bowl.jpg "$toys"/bowl-cat.jpg --size Widescreen --look manga --layout "Six panel" &
wait; ls "$out"/*.png
