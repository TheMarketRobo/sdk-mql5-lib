#!/usr/bin/env bash
# tools/test-final-stats.sh — T-55b: how a session ends, read from the source.
# (trade-feature-wave-1 Phase 18, FC-55: F-17.)
#
# POST /robot/end's contract (aws contracts/api/robot/components/robot-end.yaml) is
# {reason, final_stats}: `reason` one of six values, `final_stats` eight keys counted from
# the session's own closed deals. SDK <= 1.4.4 sent `session_id` (never read), free text in
# `reason` ("EA Shutdown: reason 1") and a CTMKR_FinalStats nothing ever filled in, so every
# end reported zero trades.
#
# No MQL compiler or terminal runs on a laptop or a CI runner, so this test reads the
# headers. It asserts the structure the contract needs:
#   1. every end is sent by post_end(), with `reason` through TMKREndReasonName() and no
#      `session_id`; end_session() gives it the reason and the stats it was given;
#   2. TMKREndReasonName() can return exactly the contract's six values (checked against
#      the aws contract too, when an aws checkout sits beside this repo);
#   3. every internal terminate() call names an ENUM_TMKR_END_REASON, so `reason` is never
#      free text again;
#   4. final_stats.total_trades is the closed-deal count: terminate() fills the stats with
#      the data collector's collect_session_stats() before end_session(), and that method
#      counts the exits among the rows read_session_deals() yields, into the one variable
#      set_total_trades() reads. The rows are, per dialect, the session's deals (MQL5) or
#      closed market orders (MQL4) carrying the robot's magic number, and the count is one
#      loop for both dialects (v1.6.0, when the trade report began to share the rows);
#   5. both ways a session begins (start_session, resume_session) record its start time;
#   6. a trade is won or lost on its whole result (sdk-mql5-lib #30): each row's money fields
#      are read from the platform's own properties, a deal's net adds the fee (DEAL_FEE on
#      MQL5), and an exit is judged on its net plus its volume's share of the commission and
#      fee its position paid on entry; on MQL4 an order's commission already covers both
#      sides, so an order is one "out" row, no row is an entry, and the order's net is the
#      result.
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
contract = root.parent.parent.parent / "aws/contracts/api/robot/components/robot-end.yaml"
CONTRACT_REASONS = {
    "normal_shutdown", "error_shutdown", "maintenance_shutdown",
    "user_request", "license_expired", "system_error",
}
failures = []


def check(ok, what):
    print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    if not ok:
        failures.append(what)


def code(path):
    """The file without comments, so prose naming a call is never counted as one."""
    text = (root / path).read_text(encoding="utf-8", errors="replace")
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return "\n".join(line.split("//", 1)[0] for line in text.splitlines())


def body(text, signature):
    """The body of the first definition whose header matches ``signature`` (a regex)."""
    m = re.search(signature + r"[^;{]*\{", text)
    if not m:
        return None
    depth, i = 1, m.end()
    while depth and i < len(text):
        depth += {"{": 1, "}": -1}.get(text[i], 0)
        i += 1
    return text[m.end():i - 1]


def region(text, macro):
    """Every `#ifdef <macro>` region of ``text``, joined (no nested #ifdef inside)."""
    return "\n".join(re.findall(r"#ifdef\s+" + macro + r"\b(.*?)#(?:else|endif)", text, flags=re.S))


def fields(text):
    """{field: expression} for every `rows[n].field = expression;` of ``text``."""
    return {k: " ".join(v.split()) for k, v in re.findall(r"\w+\[\w+\]\.(\w+)\s*=\s*([^;]+);", text)}


session = code("Core/CSessionManager.mqh")
context = code("Core/CSDKContext.mqh")
stats = code("Models/CFinalStats.mqh")
collector = code("Services/CDataCollectorService.mqh")
everything = "\n".join(
    code(p.relative_to(root)) for p in sorted(root.rglob("*.mqh")) if "tools" not in p.parts
)

print("1. the end payload")
post = body(session, r"int\s+CTMKR_SessionManager::post_end\s*\(")
end = body(session, r"bool\s+CTMKR_SessionManager::end_session\s*\(")
check(post is not None and end is not None, "CTMKR_SessionManager::post_end and ::end_session are defined")
post, end = post or "", end or ""
check(everything.count('"/robot/end"') == 1 and '"/robot/end"' in post, "post_end is the one place that sends an end")
check('"session_id"' not in post, "post_end sends no session_id (the token names the session)")
check(re.search(r'Add\(\s*"reason"', post) is not None and "TMKREndReasonName(tmkr_reason)" in post,
      "post_end sends `reason` through TMKREndReasonName()")
check(re.search(r'Add\(\s*"final_stats"\s*,\s*final_stats\.to_json\(\)', post) is not None, "post_end sends final_stats")
check(re.search(r"post_end\(\s*m_context\.token_manager\.get_token\(\)\s*,\s*tmkr_reason\s*,\s*final_stats\b", end) is not None,
      "end_session sends the reason and the stats it was given, with the session's token")

print("2. the reason vocabulary")
names = body(stats, r"string\s+TMKREndReasonName\s*\(")
returned = set(re.findall(r'return\s+"([a-z_]+)"', names or ""))
check(returned == CONTRACT_REASONS,
      f"TMKREndReasonName returns exactly the contract's six values (got {sorted(returned)})")
if contract.is_file():
    # The six are the request's "**Termination Reasons:**" list. aws#391 (aws 6cfaf149a) took
    # the closed `enum:` off `reason`, because the handler stores any string; an enum, while one
    # is still there, must name the same six. A contract with neither list fails.
    text = contract.read_text()
    terms = re.search(r"\*\*Termination Reasons:\*\*\n(.*?)\n\s*\n", text, re.S)
    listed = set(re.findall(r"^\s+- ([a-z_]+):", terms.group(1), re.M)) if terms else set()
    check(listed == CONTRACT_REASONS,
          f"the aws contract's Termination Reasons list is the same six (got {sorted(listed)}; {contract})")
    prop = re.search(r"\n        reason:\n(.*?)\n        final_stats:", text, re.S)
    enum = re.search(r"^ {10}enum:\n((?: {12}- [a-z_]+\n)+)", prop.group(1) + "\n", re.M) if prop else None
    if enum:
        named = set(re.findall(r"- ([a-z_]+)", enum.group(1)))
        check(named == CONTRACT_REASONS, f"the aws contract's reason enum is the same six ({contract})")
    else:
        print("  NOTE the aws contract types `reason` as an open string: the list above is the vocabulary")
else:
    print("  NOTE no aws checkout beside this repo: the six values are checked as embedded here")

print("3. every terminate() names an end reason")
calls = re.findall(r"\bterminate\(\s*([^,)]*)", everything)
calls = [c for c in calls if not re.match(r"(string|ENUM_TMKR_END_REASON)\s", c)]
free_text = [c for c in calls if not re.match(r"TMKR_END_[A-Z_]+$|TMKREndReasonForDeinit\(", c.strip())]
check(len(calls) >= 4, f"the four ways a session ends call terminate() ({len(calls)} found)")
check(free_text == [], f"no terminate() call passes free text as the reason ({free_text})")

print("4. final_stats.total_trades is the closed-deal count")
term = body(context, r"void\s+CTMKR_Context::terminate\s*\(\s*ENUM_TMKR_END_REASON")
check(term is not None, "CTMKR_Context::terminate(ENUM_TMKR_END_REASON, ...) is defined")
term = term or ""
fill = term.find("collect_session_stats(")
send = term.find("end_session(")
check(0 <= fill < send, "terminate() fills the stats before end_session() sends them")
collect = body(collector, r"void\s+CTMKR_DataCollectorService::collect_session_stats\s*\(") or ""
check(collect != "", "CTMKR_DataCollectorService::collect_session_stats is defined")
counted = re.findall(r"set_total_trades\(\s*(\w+)\s*\)", collect)
check(len(counted) == 1, f"one set_total_trades() call, from a counter ({counted})")
counter = counted[0] if counted else "\x00"
rows = body(collector, r"int\s+CTMKR_DataCollectorService::read_session_deals\s*\(") or ""
check(len(re.findall(r"\bread_session_deals\(", collect)) == 1 and "#ifdef" not in collect,
      "it counts the rows of read_session_deals(), in one loop for both dialects")
mql5, mql4 = region(rows, "__MQL5__"), region(rows, "__MQL4__")
row5, row4 = fields(mql5), fields(mql4)
check(all(t in mql5 for t in ("HistorySelect(", "HistoryDealsTotal()", "HistoryDealGetTicket("))
      and re.search(r"DEAL_MAGIC\s*\)\s*!=\s*tmkr_magic\s*\)\s*continue;", mql5) is not None
      and re.search(r"!=\s*DEAL_TYPE_BUY\s*&&\s*\w+\s*!=\s*DEAL_TYPE_SELL\s*\)\s*continue;", mql5) is not None,
      "MQL5's rows are the session's buy and sell deals with the robot's magic number")
entries = dict(re.findall(r"case\s+DEAL_ENTRY_(\w+)\s*:\s*return\s+\"(\w+)\"", collector))
check(entries == {"IN": "in", "OUT": "out", "INOUT": "inout", "OUT_BY": "out_by"}
      and "get_deal_entry_string(" in row5.get("entry", "") and "DEAL_ENTRY)" in row5.get("entry", ""),
      f"MQL5's rows name their DEAL_ENTRY ({entries})")
check(all(t in mql4 for t in ("OrdersHistoryTotal()", "MODE_HISTORY"))
      and re.search(r"OrderMagicNumber\(\)\s*!=\s*tmkr_magic\s*\)\s*continue;", mql4) is not None
      and re.search(r"!=\s*OP_BUY\s*&&\s*OrderType\(\)\s*!=\s*OP_SELL\s*\)\s*continue;", mql4) is not None
      and re.search(r"OrderCloseTime\(\)\s*<\s*tmkr_started_at\s*\)\s*continue;", mql4) is not None
      and row4.get("entry") == '"out"',
      "MQL4's rows are the closed market orders by magic number and close time, each an exit")
exits = re.search(r'if\(\s*(\w+)\s*!=\s*"out"\s*&&\s*\1\s*!=\s*"inout"\s*&&\s*\1\s*!=\s*"out_by"\s*\)\s*continue;\s*'
                  rf"{counter}\+\+", collect)
check(exits is not None and len(re.findall(rf"\b{counter}\+\+", collect)) == 1,
      f"each exit row counts once into `{counter}`, the value set_total_trades() sends")

print("5. the session start is recorded")
for fn in ("start_session", "resume_session"):
    b = body(session, rf"bool\s+CTMKR_SessionManager::{fn}\s*\(") or ""
    check(re.search(r"m_session_started_at\s*=\s*TimeCurrent\(\)", b) is not None,
          f"{fn} records the session's start (server time)")

print("6. a trade is won or lost on its whole result")
money = ("profit", "swap", "commission", "fee")
check(all(re.fullmatch(rf"HistoryDealGetDouble\(\s*\w+\s*,\s*DEAL_{k.upper()}\s*\)", row5.get(k, "")) for k in money + ("volume",))
      and "DEAL_POSITION_ID" in row5.get("position_id", "") and "DEAL_TIME" in row5.get("time", ""),
      "MQL5's rows read profit, swap, commission, fee (DEAL_FEE), volume, position and time from the deal")
check([row4.get(k) for k in money + ("time",)]
      == ["OrderProfit()", "OrderSwap()", "OrderCommission()", "0.0", "OrderCloseTime()"],
      "MQL4's rows read profit, swap, commission (it covers both sides) and close time from the order")
net = re.search(r"double\s+(\w+)\s*=\s*(\w+\[\w+\])\.profit\s*\+\s*\2\.swap\s*\+\s*\2\.commission\s*\+\s*\2\.fee\s*;", collect)
check(net is not None, "a deal's net is profit + swap + commission + fee")
net_name = net.group(1) if net else "\x00"
check(re.search(r'\.entry\s*!=\s*"in"\s*\)\s*continue;', collect) is not None
      and re.search(r"\+=\s*(\w+\[\w+\])\.commission\s*\+\s*\1\.fee\s*;", collect) is not None
      and re.search(r"\+=\s*\w+\[\w+\]\.volume\s*;", collect) is not None
      and len(re.findall(r"position_slot\([^;]*\.position_id\s*\)", collect)) == 2,
      "each position's entry commission + fee and entry volume are gathered by position")


def judged(text):
    """The variable `if(x > 0) won++` reads, and the counter it bumps."""
    m = re.search(r"if\(\s*(\w+)\s*>\s*0(?:\.0)?\s*\)\s*(\w+)\+\+", text)
    return (m.group(1), m.group(2)) if m else ("\x00", "\x00")


won_counter = (re.findall(r"set_winning_trades\(\s*(\w+)\s*\)", collect) or ["\x01"])[0]
lost_counter = (re.findall(r"set_losing_trades\(\s*(\w+)\s*\)", collect) or ["\x01"])[0]
result, won = judged(collect)
check(won == won_counter and re.search(rf"\b{result}\s*<\s*0(?:\.0)?\s*\)\s*{lost_counter}\+\+", collect) is not None,
      f"won and lost are counted into the values set_winning_trades()/set_losing_trades() send ({won}, {lost_counter})")
check(result != net_name and re.search(rf"\b{result}\s*=\s*{net_name}\s*;", collect) is not None
      and re.search(rf"\b{result}\s*\+=", collect) is not None,
      f"an exit is judged on `{result}`: its net (`{net_name}`) plus the entry's share, not the raw net")

if failures:
    print(f"T-55b: FAIL — {len(failures)} check(s) failed")
    sys.exit(1)
print("T-55b: PASS")
PY
