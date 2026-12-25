#!/usr/bin/env bash
# tools/test-session-state.sh — the session an indicator keeps for its next load, run rather than read.
#
# tools/simulator/ translates the SDK into C++ and gives it a small MetaTrader terminal, where a test
# indicator is loaded, taken off the chart and loaded again, in both dialects. It holds, in
# tools/simulator/session-state.cpp:
#
#   - the next load goes on in the session, also after a restart of the terminal;
#   - the file that keeps it, its name, and what is left of it on the disk show no licence key and no token;
#   - another key, another name and a changed byte open nothing: a new session starts;
#   - a file of SDK 1.6.1 or older is used once and written over, and one that nobody will use is cleaned
#     up, while one that another chart or product still needs stays as it is;
#   - an indicator the server stopped stays stopped over a reload, whichever build noted it.
#
# Like tools/test-deal-reporting.sh, this is not a compile proof: MetaEditor is the only MQL compiler.
#
# Needs clang++ (on a Mac: xcode-select --install) and python3. Without them it exits 3, "not run",
# which tools/verify-local.sh reports as a NOTE. Otherwise 0 = pass, 1 = fail.
#
# Usage: bash tools/test-session-state.sh [case ...]     all of them unless named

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

# A variable that was never set holds the same unlikely value in every run (-ftrivial-auto-var-init).
run_dialect() { # <4|5> [case ...]
  local dialect="$1"
  shift
  python3 "$SDK/tools/simulator/mql2cpp.py" "$SDK" "$dialect" --dll > "$tmp/sdk$dialect.cpp" &&
  clang++ -std=c++17 -O0 -w -fsanitize=address,undefined -fno-sanitize-recover=undefined -ftrivial-auto-var-init=pattern \
    "-D__MQL${dialect}__" "-DSDK_FILE=\"$tmp/sdk$dialect.cpp\"" -include "$SDK/tools/simulator/terminal.hpp" \
    "$SDK/tools/simulator/session-state.cpp" -o "$tmp/test$dialect" &&
  ASAN_OPTIONS=detect_leaks=0:symbolize=0 "$tmp/test$dialect" "$@"   # the test itself counts what is left
}

run_dialect 5 "$@" > "$tmp/mql5.log" 2>&1 & mql5=$!
run_dialect 4 "$@" > "$tmp/mql4.log" 2>&1 & mql4=$!
rc5=0; wait "$mql5" || rc5=$?
rc4=0; wait "$mql4" || rc4=$?

echo "MQL5 (exit $rc5):"; sed 's/^/  /' "$tmp/mql5.log"
echo "MQL4 (exit $rc4):"; sed 's/^/  /' "$tmp/mql4.log"
if [ "$rc5" -ne 0 ] || [ "$rc4" -ne 0 ]; then
  echo "test-session-state: FAIL"
  exit 1
fi
echo "test-session-state: PASS — both dialects."
