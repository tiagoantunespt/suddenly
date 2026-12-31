#!/bin/bash
# Builds the unit tests once, then runs the test classes side by side, one for every core.
set -uo pipefail
cd "$(dirname "$0")/.." || exit
log="$(mktemp -d)"
if ! swift build --build-tests >"$log/build" 2>&1; then grep -E "error:" "$log/build" | sort -u; echo "The tests don't build."; exit 1; fi
bundle="$(find .build/debug/ -maxdepth 1 -name '*.xctest' | head -1)"
classes=$(sed -nE 's/^final class ([A-Za-z]+Tests): XCTestCase.*/\1/p' Tests/ComicCoreTests/*.swift)
# A test that never ends would hold everything up without a word. After this many seconds it is stopped and named.
limit="${LIMIT:-300}"
# shellcheck disable=SC2016 # The inner shell fills these in.
echo "$classes" | log="$log" limit="$limit" bundle="$bundle" xctest="$(xcrun -f xctest)" xargs -P "${JOBS:-$(sysctl -n hw.ncpu)}" -I{} bash -c '
  perl -e "alarm shift; exec @ARGV" "$limit" "$xctest" -XCTest "$1" "$bundle" >"$log/$1" 2>&1; echo $? >"$log/$1.end"' _ {}
bad=0
for c in $classes; do
  end=$(cat "$log/$c.end")
  [ "$end" = 0 ] || bad=1
  printf '%-18s %s\n' "$c" "$(grep -E 'Executed' "$log/$c" | tail -1 | sed -E 's/^[[:space:]]*//; s/ \(.*//')"
  grep -E "error:" "$log/$c"
  [ "$end" = 0 ] || grep -q "Executed" "$log/$c" || { echo "  Stopped (exit $end) in: $(grep -E "^Test Case .* started" "$log/$c" | tail -1)"; tail -5 "$log/$c"; }
done
exit $bad
