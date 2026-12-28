#!/usr/bin/env bash
# tools/test-session-lifecycle.sh — the life of a session, run rather than read.
#
# tools/simulator/ translates the SDK into C++ and gives it a small MetaTrader terminal, whose clocks a
# test sets, and a test server, whose answers a test writes. There a test robot or indicator is put on a
# chart, in both dialects. It holds, in tools/simulator/session-lifecycle.cpp:
#
#   - a start opens one session, over TLS, for this licence, version, magic number and account;
#   - a call brings its whole text, whatever letters the names in it have;
#   - a start refused because the licence already has all its sessions is tried again every minute, for
#     seven minutes: a robot waits for that before it trades, an indicator goes on drawing;
#   - a start whose configuration the robot does not take leaves no session open at the server;
#   - an indicator whose "Allow DLL imports" is off names that setting and calls no DLL, and a robot does
#     not need it;
#   - heartbeats go out one interval of the server apart, also when they fail or the market is closed, each
#     with the next number;
#   - a token is replaced 60 seconds before it expires, counted from when it came, and every call carries
#     the one that counts;
#   - a refresh that fails is tried again for as long as the server takes the token, and one that is
#     refused ends the session, with the server's reason in the journal;
#   - a config change is applied once, and the next heartbeat says what became of it, each value with the
#     type of its input; a product whose code has switched such changes off answers no, and why;
#   - a termination the server asks for ends the session once and takes the robot off the chart, and so
#     does an end the robot asks for itself, also when the event that says so is lost; the end of
#     another product on the chart does nothing;
#   - a clean end closes the session at the server and leaves no timer and no file behind;
#   - an indicator the terminal loads again goes on in the session it had, in every time zone, also when
#     the terminal unloads its old copy only after that, or cannot delete the file that keeps the session;
#     a session that cannot go on is ended before a new one starts;
#   - a session is of one trading account: a change of account ends it, and a saved one goes on only for the
#     login and the server it was started for, whatever letters the server's name has;
#   - a connection that comes back within the documented time finds the session going on, and one that
#     does not ends the robot, which is not told that the server asked for it;
#   - a change to summer time changes nothing, in either direction, and neither does a computer clock that
#     is wrong, which the journal says once, or that is set, or a tick counter that starts again at 0.
#
# How to add a case is written at the top of that file. Like tools/test-deal-reporting.sh, this is not a
# compile proof: MetaEditor is the only MQL compiler.
#
# Needs clang++ (on a Mac: xcode-select --install) and python3. Without them it exits 3, "not run",
# which tools/verify-local.sh reports as a NOTE. Otherwise 0 = pass, 1 = fail.
#
# Usage: bash tools/test-session-lifecycle.sh [case ...]     all of them unless named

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
    "$SDK/tools/simulator/session-lifecycle.cpp" -o "$tmp/test$dialect" &&
  ASAN_OPTIONS=detect_leaks=0:symbolize=0 "$tmp/test$dialect" "$@"   # the test itself counts what is left
}

run_dialect 5 "$@" > "$tmp/mql5.log" 2>&1 & mql5=$!
run_dialect 4 "$@" > "$tmp/mql4.log" 2>&1 & mql4=$!
rc5=0; wait "$mql5" || rc5=$?
rc4=0; wait "$mql4" || rc4=$?

echo "MQL5 (exit $rc5):"; sed 's/^/  /' "$tmp/mql5.log"
echo "MQL4 (exit $rc4):"; sed 's/^/  /' "$tmp/mql4.log"
if [ "$rc5" -ne 0 ] || [ "$rc4" -ne 0 ]; then
  echo "test-session-lifecycle: FAIL"
  exit 1
fi
echo "test-session-lifecycle: PASS — both dialects."
