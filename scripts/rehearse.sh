#!/bin/bash
# Runs the real app through lists of interface steps, each in its own copy of the app.
# Usage: scripts/rehearse.sh [steps.txt …]   (all of Tests/Rehearsals by default; OUT=<folder> keeps the screenshots, JOBS=<n> runs that many at a time, APP=<app> tries that debug build)
set -uo pipefail
cd "$(dirname "$0")/.." || exit
[ $# -gt 0 ] || set -- Tests/Rehearsals/*.txt
for steps in "$@"; do [ -f "$steps" ] || { echo "There is no $steps"; exit 1; }; done
if [ -z "${SKIP_BUILD:-}" ]; then scripts/build-app.sh debug | grep -E "error|Built"; [ "${PIPESTATUS[0]}" = 0 ] || exit 1; fi
export OUT="${OUT:-$(mktemp -d)}" port=$((20000 + RANDOM % 20000))
mkdir -p "$OUT"
python3 Tests/Rehearsals/stand-in.py $port >"$OUT/stand-in.log" 2>&1 & server=$!
trap 'kill $server 2>/dev/null' EXIT

# Windows open without their little zoom: it never ends while the display is asleep, and clicks land beside where they should.
# Nothing here may take longer than a minute, touch the keychain, the person's account, comics or agents, or restore old windows.
run() {
  name="$(basename "$1" .txt)" home="$OUT/$name.home" ai="http://localhost:$port"; mkdir -p "$home/.cursor"
  [ "$name" = nobody ] && ai=""  # No key and no account
  [ "$name" = claude ] && mkdir -p "$home/Library/Application Support/Claude" "$home/Library/Application Support/Claude-Work/Claude Extensions"  # Two Claudes
  SUDDENLY_HOME="$home" SUDDENLY_ACCOUNT="$home/account.json" SUDDENLY_COMICS="$home/Comics" SUDDENLY_SERVER="http://localhost:$port/$name" \
  SUDDENLY_FAKE_AI="$ai" SUDDENLY_REHEARSAL="$(realpath "$1")" \
    perl -e 'alarm 60; exec @ARGV' "${APP:-build/debug/Suddenly.app}"/Contents/MacOS/Suddenly -ApplePersistenceIgnoreState YES -NSAutomaticWindowAnimationsEnabled NO >"$OUT/$name.log" 2>/dev/null
}
export -f run
# More at once and the app is too busy to keep up with the steps.
printf '%s\0' "$@" | xargs -0 -n 1 -P "${JOBS:-4}" bash -c 'run "$1"' _; bad=$?
for steps in "$@"; do name="$(basename "$steps" .txt)"; echo "$name: $(tail -1 "$OUT/$name.log")"; grep -A1 "^FAIL" "$OUT/$name.log"; done
exit $bad
