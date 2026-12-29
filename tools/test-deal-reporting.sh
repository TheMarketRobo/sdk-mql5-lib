#!/usr/bin/env bash
# tools/test-deal-reporting.sh — the trade report (SDK v1.6.0), run rather than read.
#
# The other tests here read the headers' text. This one runs them: tools/simulator/ translates the
# SDK into C++ and gives it a small MetaTrader terminal, where a test robot starts a session, trades
# and beats against a test server, in both dialects. It holds, in tools/simulator/deal-reporting.cpp:
#
#   - without `telemetry.deals: true` in the answers, a heartbeat is v1.5.0's, byte for byte, and
#     neither the trade history nor the open positions are read;
#   - with it, a heartbeat carries this robot's deals of this session and its open positions, with
#     the agreed fields and nothing else: no comment, no manual trade, no other robot's trade, and
#     on a netting account no position somebody else holds a part of;
#   - at most 50 deals a beat, each one sent again until the server acknowledges it, across lost
#     answers, failed beats, a changed switch and MetaTrader 4's out-of-order tickets;
#   - a beat with trades that fails goes out again without them, and a session never ends over it;
#   - with `telemetry.deals_at_end: true` as well, POST /robot/end carries the deals no beat brings any
#     more, also those a lost beat left behind; without it, that request is what it always was; and an
#     end the server refuses goes out again without them;
#   - without its two arrays, every request of a session with the report on is the one it sends with
#     the report off: the same random trades, change requests, refusals and lost answers, run twice;
#   - the totals of POST /robot/end, against sums worked out by hand;
#   - the strategy tester sends nothing.
#
# It is not a compile proof: MetaEditor is the only MQL compiler, and both dialects are compiled there
# before a release. When the SDK starts to use a terminal function the simulator does not have, clang++
# names it: add it to tools/simulator/terminal.hpp.
#
# Needs clang++ (on a Mac: xcode-select --install) and python3. Without them it exits 3, "not run",
# which tools/verify-local.sh reports as a NOTE. Otherwise 0 = pass, 1 = fail.
#
# Usage: bash tools/test-deal-reporting.sh

set -u

SDK="$(cd "$(dirname "$0")/.." && pwd)" || exit 1

for tool in clang++ python3; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "NOTE: not run, because $tool is not installed."
    exit 3
  fi
done

tmp="$(mktemp -d)" || exit 1
trap 'rm -rf "$tmp"' EXIT

run_dialect() { # <4|5>
  python3 "$SDK/tools/simulator/mql2cpp.py" "$SDK" "$1" > "$tmp/sdk$1.cpp" &&
  clang++ -std=c++17 -O1 -g -w -fsanitize=address,undefined -fno-sanitize-recover=undefined \
    "-D__MQL$1__" "-DSDK_FILE=\"$tmp/sdk$1.cpp\"" -include "$SDK/tools/simulator/terminal.hpp" \
    "$SDK/tools/simulator/deal-reporting.cpp" -o "$tmp/test$1" &&
  ASAN_OPTIONS=symbolize=0 "$tmp/test$1"   # on a Mac, naming the functions of a crash can wait forever
}

run_dialect 5 > "$tmp/mql5.log" 2>&1 & mql5=$!
run_dialect 4 > "$tmp/mql4.log" 2>&1 & mql4=$!
rc5=0; wait "$mql5" || rc5=$?
rc4=0; wait "$mql4" || rc4=$?

echo "MQL5 (exit $rc5):"; sed 's/^/  /' "$tmp/mql5.log"
echo "MQL4 (exit $rc4):"; sed 's/^/  /' "$tmp/mql4.log"
if [ "$rc5" -ne 0 ] || [ "$rc4" -ne 0 ]; then
  echo "test-deal-reporting: FAIL"
  exit 1
fi
echo "test-deal-reporting: PASS — both dialects."
