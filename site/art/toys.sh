#!/bin/bash
# Renders the toys the page needs, as transparent layers for the first panel and as photos for the example comics.
# Usage: site/art/toys.sh <folder>. Needs Blender 5; takes about four minutes.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p "$1"; out="$(cd "$1" && pwd)"
blender=/Applications/Blender.app/Contents/MacOS/Blender
r() { # name, scene, width, samples, options
  local to="$out/$1"; shift
  "$blender" -b --factory-startup --python video/photos/shoot.py -- "$1" "$to" "${@:2}" 2>&1 | grep -E "Error|Traceback|line " || true
  echo "$to"
}
l() { r "$1.png" layer "${@:2}" clear=1; }

cat="1500 128 layer=cat at=-4.55,-2.2,2.55 lens=88 ratio=1 exposure=0.25"
light="1300 128 layer=light at=5.7,5.6,4.7 lens=76 ratio=1.12 exposure=0.25"
far="2600 96 layer=far at=0.35,6,1.9 lens=34 ratio=0.22"
near="2600 96 layer=near at=0.35,1.5,0.4 lens=34 ratio=0.22"
sky="2000 96 at=0.35,0,4.85 lens=40 ratio=0.625 exposure=0.25 moon=12.5,6.5 clouds=3.6,12.7/-13.6,2.9/6.5,6.0"
l cat-lit $cat lit=1 pupils=0      # The page draws the pupils itself, so they can follow the pointer.
l cat-dark $cat
l light-lit $light lit=1
l light-dark $light
l things-lit $sky layer=things lit=1
l sky-dark $sky layer=sky f=8
l far-lit $far lit=1 exposure=0.6  # Brighter than the rest: the look leaves dark water nearly black.
l far-dark $far exposure=0.25
l near-lit $near lit=1 exposure=1.25
l near-dark $near exposure=0.25

r beach.jpg beach 1800 128 ratio=0.6667 exposure=0.5
r beach-robot.jpg beach 1500 128 ratio=0.8 at=2.1,-0.4,3.3 lens=92 exposure=0.5
r beach-cat.jpg beach 1500 128 ratio=0.8 at=-3.5,-1.2,3.05 lens=104 exposure=0.5
r cake.jpg cake 1500 128 ratio=1.0 lens=44 aim=4.6 exposure=0.25
r space.jpg space 1800 128 ratio=0.6667 exposure=0.45
r space-cat.jpg space 1500 128 ratio=0.8 at=-1.45,-1.6,3.45 lens=98 exposure=0.45
r bowl.jpg bowl 1800 128 ratio=0.6667 exposure=0.25
r bowl-robot.jpg bowl 1500 128 ratio=0.8 at=-3.0,0.6,3.9 lens=100 exposure=0.25
r bowl-cat.jpg bowl 1500 128 ratio=0.8 at=2.7,0,3.15 lens=104 exposure=0.25

# For the covers of two novels.
r novel.jpg novel 1700 96 ratio=1.5452 exposure=0.35
r hungry.jpg hungry 1700 128 ratio=1.61
