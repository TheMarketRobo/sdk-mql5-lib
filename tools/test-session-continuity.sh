#!/usr/bin/env bash
# tools/test-session-continuity.sh — what a session keeps when the network or the terminal is
# not ready, read from the source (sdk-mql5-lib #38 and #39).
#
# Two behaviours, each a structural read of the headers (no MQL compiler or terminal runs on
# a laptop or a CI runner):
#   1. A refused heartbeat keeps its change results (#38). A heartbeat is kept until the server
#      confirms it with a 200, and sent again as it was. Until this fix a 409 and a 5xx deleted
#      it, and with it the config or symbol change results it carried: the server, still
#      waiting for them, sent the change again with its next 200 and the robot made it twice.
#      Now no failure path deletes it, and a 409 changes only its sequence number.
#   2. A session started before the first quote counts its trades (#39). TimeCurrent() is 0
#      until the terminal has a quote, and collect_session_stats() counts nothing from a start
#      of 0. The start is now worked out at the first quote from the tick counter, which nobody
#      sets, and every call of collect_session_stats() settles it first.
#
# The behavioural proof is the simulator (tools/simulator, a_change_is_made_once() with 409, 500
# and 503), which tools/test-deal-reporting.sh runs.
#
# A step of ci.yml's required job `sdk-behaviour` and a gate of tools/verify-local.sh. Exit 0 = pass, 1 = fail.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if ! command -v python3 >/dev/null 2>&1; then
  echo "ERROR: python3 not found on PATH (this test parses the headers with it)."
  exit 1
fi

exec python3 - "$ROOT" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
failures = []


def check(ok, what):
    print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    if not ok:
        failures.append(what)


def source(path):
    raw = (root / path).read_bytes()
    if raw[:2] in (b"\xff\xfe", b"\xfe\xff"):
        return raw.decode("utf-16")
    return raw.decode("utf-8-sig", errors="replace")


def code(path):
    """The source with comments blanked (newlines kept). String and char literals stay, with
    any brace in them made a "_", so a brace in a message cannot end a function body."""
    text, out, i = source(path), [], 0
    n = len(text)
    while i < n:
        if text.startswith("//", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i))
            i = j
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append(re.sub(r"[^\n]", " ", text[i:j]))
            i = j
        elif text[i] in "'\"":
            q, j = text[i], i + 1
            while j < n and text[j] != q and text[j] != "\n":
                j += 2 if text[j] == "\\" else 1
            out.append(re.sub(r"[{}]", "_", text[i:j + 1]))
            i = j + 1
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


DEF = re.compile(r"\b(\w+)::(~?\w+)\s*\([^;{)]*\)\s*(?:const\s*)?\{")


def definitions(text):
    """Every out-of-class method definition: (Class::name, body start, body end)."""
    found = []
    for m in DEF.finditer(text):
        depth, i = 1, m.end()
        while depth and i < len(text):
            depth += {"{": 1, "}": -1}.get(text[i], 0)
            i += 1
        found.append((f"{m.group(1)}::{m.group(2)}", m.end(), i - 1))
    return found


def body(text, name):
    for found, start, end in definitions(text):
        if found == name:
            return text[start:end]
    return ""


def enclosing(text, pos):
    for found, start, end in definitions(text):
        if start <= pos < end:
            return found
    return None


sources = sorted(p.relative_to(root) for p in root.rglob("*.mq[h45]") if "tools" not in p.parts)
codes = {str(p): code(p) for p in sources}
ctx = codes["Core/CSDKContext.mqh"]
hb = codes["Core/CHeartbeatManager.mqh"]
sm = codes["Core/CSessionManager.mqh"]

print("1. a refused heartbeat keeps its change results (#38)")
on_timer = body(ctx, "CTMKR_Context::on_timer")
check(on_timer != "", "CTMKR_Context::on_timer is defined")
check("reset_confirmation_state" not in on_timer,
      "no branch of on_timer deletes the waiting heartbeat (a 409, a 5xx, a transport error)")
seq = body(hb, "CTMKR_HeartbeatManager::handle_sequence_error")
check(seq != "", "CTMKR_HeartbeatManager::handle_sequence_error is defined")
check("reset_confirmation_state" not in seq, "a 409 does not delete the waiting heartbeat")
check(re.search(r'(\w+)\s*=\s*m_pending_heartbeat_data\s*\[\s*"sequence"\s*\]\s*;[\s\S]*?'
                r'\1\s*\.\s*set_long\(\s*m_sequence\s*\+\s*1\s*\)', seq) is not None,
      "a 409 gives the waiting heartbeat the sequence the server expects")
build = body(hb, "CTMKR_HeartbeatManager::build_heartbeat_payload")
check(re.search(r"if\s*\(\s*m_waiting_for_confirmation\s*&&\s*CheckPointer\(\s*m_pending_heartbeat_data"
                r"\s*\)\s*!=\s*POINTER_INVALID\s*\)\s*\{[^}]*return\s+m_pending_heartbeat_data\s*;",
                build) is not None,
      "a heartbeat still waiting is sent again as it was")
# A call sits inside a method body; the declaration and the definition's own header do not.
calls = [f"{p}: {enclosing(t, m.start())}" for p, t in codes.items()
         for m in re.finditer(r"\breset_confirmation_state\s*\(", t)
         if enclosing(t, m.start()) is not None]
check(calls == [], f"nothing calls reset_confirmation_state() ({calls})")
deleters = sorted({enclosing(hb, m.start()) or "?"
                   for m in re.finditer(r"\bdelete\s+m_pending_heartbeat_data\b", hb)})
allowed = ["CTMKR_HeartbeatManager::process_heartbeat_response",
           "CTMKR_HeartbeatManager::reset_confirmation_state",
           "CTMKR_HeartbeatManager::~CTMKR_HeartbeatManager"]
check(set(deleters) <= set(allowed) and "CTMKR_HeartbeatManager::process_heartbeat_response" in deleters,
      f"the waiting heartbeat is deleted only once a 200 confirmed it, or with the manager ({deleters})")

print("2. a session started before the first quote counts its trades (#39)")
pairs = re.findall(r"m_session_started_at\s*=\s*TimeCurrent\(\)\s*;\s*m_session_started_tick\s*=\s*GetTickCount\(\)\s*;", sm)
starts = re.findall(r"m_session_started_at\s*=\s*TimeCurrent\(\)", sm)
check(len(starts) >= 2 and len(pairs) == len(starts),
      f"every start keeps the tick counter beside the server's time ({len(pairs)} of {len(starts)})")
for name in ("start_session", "resume_session"):
    check(re.search(r"m_session_started_tick\s*=\s*GetTickCount\(\)", body(sm, f"CTMKR_SessionManager::{name}")),
          f"{name} keeps it")
settle = body(sm, "CTMKR_SessionManager::settle_start_time")
check(settle != "", "CTMKR_SessionManager::settle_start_time is defined")
check(re.search(r"if\s*\(\s*m_session_started_at\s*>\s*0\b[^)]*\)\s*return\s*;", settle) is not None,
      "it leaves a start it already knows alone")
check(re.search(r"(\w+)\s*=\s*TimeCurrent\(\)\s*;\s*if\s*\(\s*\1\s*<=\s*0\s*\)\s*return\s*;", settle) is not None,
      "it waits while the terminal has no quote")
check(re.search(r"(\w+)\s*=\s*TimeCurrent\(\)\s*;[\s\S]*?"
                r"m_session_started_at\s*=\s*\1\s*-\s*TMR_SecondsSince\(\s*m_session_started_tick\s*\)\s*;", settle) is not None,
      "at the first quote the start is that quote's time less the time the tick counter says passed")
timer_settle = on_timer.find("session_manager.settle_start_time()")
check(0 <= timer_settle < on_timer.find("build_heartbeat_payload"),
      "on_timer settles the start on every tick, before the heartbeat")
users = []
for p, t in codes.items():
    for m in re.finditer(r"\bcollect_session_stats\s*\(", t):
        fn = enclosing(t, m.start())
        if fn is None or fn.endswith("::collect_session_stats"):
            continue
        fn_body = body(t, fn)
        at = fn_body.find(t[m.start():m.end()]) if fn_body else -1
        settled = fn_body.find("settle_start_time()")
        users.append((f"{p}: {fn}", 0 <= settled < at))
check(users != [] and all(ok for _, ok in users),
      f"every caller of collect_session_stats() settles the start first ({users})")

if failures:
    print(f"session-continuity: FAIL — {len(failures)} check(s) failed")
    sys.exit(1)
print("session-continuity: PASS")
PY
