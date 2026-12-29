#!/usr/bin/env bash
# tools/test-sdk-identity.sh — what a robot says about itself, read from the source (SDK v1.5.0).
#
# Four behaviours, each a structural read of the headers (no MQL compiler or terminal runs on
# a laptop or a CI runner):
#   1. One version. TMKR_SDK_VERSION is defined once, and it is the only place the version is
#      written: no string literal in Services/ carries a version-shaped number (until v1.5.0 the
#      WinINet user agent said "TheMarketRoboSDK/1.0" whatever the SDK was), the user agent reads
#      the define, and /robot/start sends it as top-level "sdk_version" — never inside
#      static_fields, whose server schema takes no new keys.
#   2. A shared magic number is shown. A started robot reads the "warnings" of the 200 reply and
#      shows MAGIC_NUMBER_IN_USE as a user error; a code the SDK does not know is logged, never
#      alerted. Every lookup is a node the code tests before it uses (the rule the aws
#      sdk-error-codes test applies to start_session: no member call straight off a lookup).
#   3. Quiet by default. The SDK's own log level starts at TMKR_LOG_ERROR, and nothing in the
#      SDK raises it: full verbosity is a developer's opt-in.
#   4. Every name is the SDK's own. A product includes the headers as text, so their macros, functions,
#      variables and types share one namespace with the product's. Each begins as an SDK name does
#      (TMKR, TMR_, SDK, …), or is on the list below with its reason.
#
# The wrapper's tools/gate-sdk-version-consistency.sh (a required CI job there) checks the
# first half of 1 again, from the other side of the gitlink.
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


def scan(text):
    """(code, literals): the text with comments blanked (newlines kept) and every "..." literal
    as (line, body). Char literals are skipped, so a quote inside one opens no string."""
    out, lits, i, n, line = [], [], 0, len(text), 1
    while i < n:
        c = text[i]
        if text.startswith("//", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i))
            i = j
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append(re.sub(r"[^\n]", " ", text[i:j]))
            line += text.count("\n", i, j)
            i = j
        elif c in "'\"":
            j, body = i + 1, []
            while j < n and text[j] != c and text[j] != "\n":
                step = 2 if text[j] == "\\" else 1
                body.append(text[j:j + step])
                j += step
            if c == '"':
                lits.append((line, "".join(body)))
            out.append(text[i:j + 1])
            i = j + 1
        else:
            if c == "\n":
                line += 1
            out.append(c)
            i += 1
    return "".join(out), lits


def code(path):
    return scan(source(path))[0]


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


sources = sorted(p.relative_to(root) for p in root.rglob("*.mq[h45]") if "tools" not in p.parts)
session = code("Core/CSessionManager.mqh")

print("1. one version")
defines = [str(p) for p in sources
           if re.search(r'^\s*#define\s+TMKR_SDK_VERSION\s+"\d+\.\d+\.\d+"', code(p), re.M)]
check(defines == ["Core/CSDKConstants.mqh"],
      f"TMKR_SDK_VERSION is defined once, as MAJOR.MINOR.PATCH, in Core/CSDKConstants.mqh ({defines})")
services = [p for p in sources if p.parts[0] == "Services"]
check(len(services) >= 4, f"Services/ holds the transport sources ({len(services)} found)")
literal_hits = []
for p in services:
    text = source(p)
    lines = text.split("\n")
    for ln, lit in scan(text)[1]:
        if re.search(r"\d+\.\d+", lit) and not re.match(r"\s*#property\s+version\b", lines[ln - 1]):
            literal_hits.append(f'{p}:{ln} "{lit}"')
check(literal_hits == [], f"no string literal in Services/ carries a version ({literal_hits})")
check(re.search(r'StringFormat\(\s*"TheMarketRoboSDK/%s[^"]*"\s*,\s*TMKR_SDK_VERSION\b',
                code("Services/CWinINetHttpService.mqh")) is not None,
      "the WinINet user agent is TheMarketRoboSDK/<TMKR_SDK_VERSION>")
start = body(session, r"bool\s+CTMKR_SessionManager::start_session\s*\(") or ""
check(start != "", "CTMKR_SessionManager::start_session is defined")
check(re.search(r'(\w+)\.set_string\(\s*TMKR_SDK_VERSION\s*\)[\s\S]*?payload\.Add\(\s*"sdk_version"\s*,\s*\1\s*\)',
                start) is not None,
      'start_session adds "sdk_version" to the payload itself, from TMKR_SDK_VERSION')
check('"sdk_version"' not in code("Services/CDataCollectorService.mqh"),
      "sdk_version is not a static field (the server's static_fields schema takes no new keys)")

print("2. a shared magic number is shown")
check(re.search(r"if\s*\(\s*m_is_active\s*&&\s*!\s*is_indicator\s*\)\s*show_start_warnings\(\s*body\s*\)",
                start) is not None,
      "start_session reads the warnings of a started robot only")
check(re.search(r"\[\s*\"[^\"]+\"\s*\]\s*\.", start) is None,
      "start_session calls no member straight off a lookup (aws sdk-error-codes rule)")
warn = body(session, r"void\s+CTMKR_SessionManager::show_start_warnings\s*\(") or ""
check(warn != "", "CTMKR_SessionManager::show_start_warnings is defined")
check('body["warnings"]' in warn and "TMKR_JA_ARRAY" in warn,
      'it reads body["warnings"] and goes on only when that is an array')
check(re.search(r"\[\s*\"[^\"]+\"\s*\]\s*\.", warn) is None,
      "it calls no member straight off a lookup: every node is tested before it is used")
alerts = re.findall(r"\bTMKRUserError\w*\(", warn)
guard = re.search(r'if\s*\(\s*tmkr_code\s*!=\s*"MAGIC_NUMBER_IN_USE"\s*\)', warn)
check(alerts == ["TMKRUserErrorWithDetails("] and guard is not None and guard.start() < warn.find(alerts[0]),
      f"MAGIC_NUMBER_IN_USE, and only it, is shown as a user error ({alerts})")
for key in ("magic_number", "symbols", "conflicting_session_count"):
    check(f'tmkr_warning["{key}"]' in warn, f"the warning's {key} reaches the message")

print("3. quiet by default")
logger = code("Utils/CSDKLogger.mqh")
check(re.search(r"ENUM_TMKR_LOG_LEVEL\s+g_sdk_log_level\s*=\s*TMKR_LOG_ERROR\s*;", logger) is not None,
      "the SDK's log level starts at TMKR_LOG_ERROR")
raisers = [str(p) for p in sources
           if re.search(r"(TMKRSetLogLevel|SDKSetLogLevel)\(\s*(TMKR|SDK)_LOG_(ALL|INFO|WARNING)\b", code(p))]
check(raisers == [], f"nothing in the SDK raises the level on a product's behalf ({raisers})")

print("4. every name is the SDK's own")
OWN = re.compile(r"TMKR|TMR_|Tmr|SDK|C?THEMARKETROBO_|[CIS]TMKR_|ENUM_TMKR_|g_(tmkr|tmr|sdk)_")
KEPT = {
    "CSDK_ERROR_CATALOG_GENERATED_MQH": "the generator of that file writes it, in the backend's repository",
    "GetUserFriendlyErrorMessage": "a test in the backend's repository reads it by name",
    "GetUserFriendlyHTTPMessage": "a test in the backend's repository reads it by name",
    "GetCodeForMqlError": "a test in the backend's repository reads it by name",
    "GetCodeForHTTPStatus": "a test in the backend's repository reads it by name",
}


def names(path):
    """Every name the header adds to a product, as (line, kind, name): its macros and, outside every
    body, its functions, variables and types. Not the members of an enum: products use them by name."""
    found, outside, rest, imported = [], [], False, False
    for ln, line in enumerate(re.sub(r'"(\\.|[^"\\\n])*"|\'(\\.|[^\'\\\n])*\'', "0", code(path)).split("\n"), 1):
        if rest or re.match(r"\s*#", line):   # a directive goes on after a line that ends in a backslash
            m = None if rest else re.match(r"\s*#\s*(define|import)\b\s*(\w*)", line)
            if m and m.group(1) == "define":
                found.append((ln, "macro", m.group(2)))
            elif m:
                imported = line.strip() != "#import"
            rest = line.rstrip().endswith("\\")
        elif not imported:                     # between #import "x.dll" and #import stand the DLL's names
            outside += [(c, ln) for c in line + "\n"]
    text, lines, depth = "", [], 0
    for c, ln in outside:                      # a body becomes {}, so each statement ends with ; or {}
        depth -= c == "}"
        if depth == 0:
            text += c
            lines.append(ln)
        depth += c == "{"
    for m in re.finditer(r"[^;}]+", text):
        part = m.group().split("{")[0].split("=")[0]
        n = (re.match(r"\s*(class|struct|enum|interface)\s+(\w+)", part)
             or re.match(r"\s*(?:\w+[\s*&]+)+()(\w+)\s*(?:[(\[]|$)", part))
        if n:
            kind = n.group(1) or ("function" if "(" in part else "variable")
            found.append((lines[m.start() + n.start(2)], kind, n.group(2)))
    return found


everything = [(str(p), *found) for p in sources for found in names(p)]
kinds = {kind: sum(1 for row in everything if row[2] == kind) for kind in ("macro", "function", "variable", "class")}
check(kinds["macro"] > 150 and kinds["function"] > 40 and kinds["variable"] >= 1 and kinds["class"] > 20,
      f"the headers' names are read ({kinds})")
others = [f"{path}:{ln} {name}" for path, ln, kind, name in everything
          if not OWN.match(name) and name not in KEPT
          and path != "TMKR_Compat.mqh"        # the old names, each another word for one of today's
          and not (path == "TMR_Platform.mqh"  # names of MetaTrader 5 that MetaTrader 4 lacks
                   and re.match(r"(ACCOUNT|ORDER_TYPE|SYMBOL|TERMINAL)_", name))]
check(others == [], f"every macro, function, variable and type begins as an SDK name ({len(others)} do not)")
for other in others:
    print(f"         {other}")
gone = sorted(set(KEPT) - {name for _, _, _, name in everything})
check(gone == [], f"the list of the other names holds none that is gone ({gone})")

if failures:
    print(f"sdk-identity: FAIL — {len(failures)} check(s) failed")
    sys.exit(1)
print("sdk-identity: PASS")
PY
