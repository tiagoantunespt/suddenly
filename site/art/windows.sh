#!/bin/bash
# Takes the screenshots: the real app opens the example comics and photographs its own windows. Nothing comes to the front.
# Usage: site/art/windows.sh <folder with comics.sh's comics> <folder for the pictures> [The Keeper.suddenly]
# The Keeper is the comic the film makes; without it, its pictures are left alone.
set -euo pipefail
cd "$(dirname "$0")/../.."
comics="$(cd "$1" && pwd)"; mkdir -p "$2"; out="$(cd "$2" && pwd)"
copy() { rm -rf "$out/$2.suddenly"; cp -R "$1" "$out/$2.suddenly"; }
copy "$comics/holiday.suddenly" "Day Three"; copy "$comics/birthday.suddenly" Seven; copy "$comics/space.suddenly" "One Small Step"
steps=(site/art/windows/{guide,holiday,birthday,space}.txt)
[ $# -lt 3 ] || { copy "$3" "The Keeper"; steps+=(site/art/windows/keeper.txt); }
OUT="$out" scripts/rehearse.sh "${steps[@]}"
