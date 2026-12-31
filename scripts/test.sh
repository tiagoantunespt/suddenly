#!/bin/bash
# Builds the unit tests once, then runs every test class side by side.
set -uo pipefail
cd "$(dirname "$0")/.." || exit
log="$(mktemp -d)"
if ! swift build --build-tests >"$log/build" 2>&1; then grep -E "error:" "$log/build" | sort -u; echo "The tests don't build."; exit 1; fi
bundle="$(find .build/debug/ -maxdepth 1 -name '*.xctest' | head -1)"
classes=$(sed -nE 's/^final class ([A-Za-z]+Tests): XCTestCase.*/\1/p' Tests/ComicCoreTests/*.swift)
pids=()
for c in $classes; do xcrun xctest -XCTest "$c" "$bundle" >"$log/$c" 2>&1 & pids+=("$!:$c"); done
bad=0
for p in "${pids[@]}"; do
  c="${p#*:}"; wait "${p%%:*}" || bad=1
  printf '%-18s %s\n' "$c" "$(grep -E 'Executed' "$log/$c" | tail -1 | sed -E 's/^[[:space:]]*//; s/ \(.*//')"
  grep -E "error:" "$log/$c"
done
exit $bad
