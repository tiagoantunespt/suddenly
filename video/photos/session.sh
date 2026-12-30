#!/bin/bash
# Makes the film's page in the real app (needs the debug build), without any AI. Usage: video/photos/session.sh <folder>
# It takes half a minute with a window on the screen. Don't click on that window: a real click gets in the way of the played ones, and then this stops.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p "$1"; out="$(cd "$1" && pwd)"
steps() { # Fills in a list of steps and plays it. An empty address means an app without keys: it letters by its own rules, as it does for anyone who adds none.
  sed -e "s#\$PHOTOS#$PWD/video/public/photos#g" "${@:2}" "video/photos/$1.txt" >"$out/$1.txt"
  SUDDENLY_FAKE_AI="" SUDDENLY_REHEARSAL="$out/$1.txt" OUT="$out" perl -e 'alarm 70; exec @ARGV' build/debug/Suddenly.app/Contents/MacOS/Suddenly -ApplePersistenceIgnoreState YES >"$out/$1.log" 2>/dev/null || true
  grep -A1 "^FAIL" "$out/$1.log" || true; echo "$1: $(tail -1 "$out/$1.log")"; grep -q "^All steps passed" "$out/$1.log"
}
steps session
read -r x y x2 y2 <<<"$(.build/debug/artwork film grip "$out/lettered.suddenly")"
far() { python3 -c "print($1 + ($2 - $1) * 1.42)"; }
steps session-2 -e "s/\$X3/$(far "$x" "$x2")/" -e "s/\$Y3/$(far "$y" "$y2")/" -e "s/\$X2/$x2/" -e "s/\$Y2/$y2/" -e "s/\$X/$x/g" -e "s/\$Y/$y/g"
