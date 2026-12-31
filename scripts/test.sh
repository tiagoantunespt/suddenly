#!/bin/bash
# Builds the unit tests once, then runs the test classes side by side, one for every core.
set -uo pipefail
cd "$(dirname "$0")/.." || exit
log="$(mktemp -d)"
if ! swift build --build-tests >"$log/build" 2>&1; then grep -E "error:" "$log/build" | sort -u; echo "The tests don't build."; exit 1; fi
bundle="$(find .build/debug/ -maxdepth 1 -name '*.xctest' | head -1)"
classes=$(sed -nE 's/^final class ([A-Za-z]+Tests): XCTestCase.*/\1/p' Tests/ComicCoreTests/*.swift)
# A test that never ends would hold everything up without a word. After this many seconds it is stopped, and says where it was.
limit="${LIMIT:-300}"
cat >"$log/run" <<'EOF'
my ($limit, $log, @test) = @ARGV;
my $pid = fork // die;
if (!$pid) { open STDOUT, ">", $log; open STDERR, ">&", STDOUT; exec @test }
my $late = 0;
$SIG{ALRM} = sub { $late = 1; system "sample $pid 1 -file $log.stuck >/dev/null 2>&1"; kill 9, $pid };
alarm $limit;
1 until waitpid($pid, 0) == $pid;
exit($late ? 14 : $? & 127 || $? >> 8);
EOF
echo "$classes" | xargs -P "${JOBS:-$(sysctl -n hw.ncpu)}" -I{} \
  sh -c 'perl "$1/run" "$2" "$1/$5" "$3" -XCTest "$5" "$4"; echo $? >"$1/$5.end"' _ "$log" "$limit" "$(xcrun -f xctest)" "$bundle" {}
bad=0
for c in $classes; do
  end=$(cat "$log/$c.end")
  [ "$end" = 0 ] || bad=1
  printf '%-18s %s\n' "$c" "$(grep -E 'Executed' "$log/$c" | tail -1 | sed -E 's/^[[:space:]]*//; s/ \(.*//')"
  grep -E "error:" "$log/$c"
  [ "$end" = 0 ] || grep -q "Executed" "$log/$c" || { echo "  Stopped (exit $end) in: $(grep -E "^Test Case .* started" "$log/$c" | tail -1)"; tail -5 "$log/$c"; }
  # Only the threads that are in our code.
  [ ! -f "$log/$c.stuck" ] || awk '/^ +[0-9]+ Thread_/ { if (t ~ /PackageTests/) print t; t = "" } /^Total number/ { exit } { t = t "\n" $0 } END { if (t ~ /PackageTests/) print t }' "$log/$c.stuck" | cut -c1-220 | head -200
done
exit $bad
