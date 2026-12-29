#!/usr/bin/env bash
# tools/test-docs.sh — the documents say what the headers do.
#
# A vendor writes a product from README.md and docs/, and the compiler never reads those. So this reads
# both, the documents and the headers, and compares them:
#   1. Names. Every SDK name in a document or in a header's comment exists in the headers, and a
#      constant that a document prints has the value it has there.
#   2. The switch. A product is built without the SDK by TMR_SDK_DISABLED, defined before the include.
#   3. The reference. docs/API_REFERENCE.md has every public method of the base class and of the symbol
#      gate, the conditions of a dependent input are the config schema's, and no document says that the
#      SDK takes a symbol out of the Market Watch.
#   4. Versions. No document prints one version as the one a reader has: it would be old at the next.
#   5. Include paths. Each one that names the SDK's folder is a file, letter by letter.
#   6. Messages. Each journal line or alert that a document quotes is one the headers print.
#   7. Links. Each one leads to a file, and its #part to a heading there.
#   8. Failures. The documents name the times after which the SDK tries again and gives up, and those
#      are the headers' times.
#   9. The agreement. No document says that using the SDK is consent to one: the SDK's licence asks for
#      none, and the Programmer Obligations bind the vendors who accepted them.
#
# docs/PROGRAMMER_OBLIGATIONS.md is left out: it is an agreement, and its text is not changed here.
# The change list above TMKR_SDK_VERSION is left out too: it tells what earlier versions had.
#
# A step of ci.yml's required job `sdk-behaviour` and a gate of tools/verify-local.sh. Exit 0 = pass, 1 = fail.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if ! command -v python3 >/dev/null 2>&1; then
  echo "ERROR: python3 not found on PATH (this test reads the documents and the headers with it)."
  exit 1
fi

exec python3 - "$ROOT" <<'PY'
import json
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
failures = []


def check(ok, what, places=()):
    print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    for place in places:
        print(f"         {place}")
    if not ok:
        failures.append(what)


def source(path):
    raw = (root / path).read_bytes()
    if raw[:2] in (b"\xff\xfe", b"\xfe\xff"):
        return raw.decode("utf-16")
    return raw.decode("utf-8-sig", errors="replace")


def split(text):
    """(code, comments): the same text twice, each with the other's letters blanked, line for line."""
    code, comments, i = [], [], 0
    for m in re.finditer(r'"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'|//[^\n]*|/\*.*?\*/', text, re.S):
        blank = re.sub(r"[^\n]", " ", m.group())
        is_comment = m.group()[0] == "/"
        between = text[i:m.start()]
        code += [between, blank if is_comment else m.group()]
        comments += [re.sub(r"[^\n]", " ", between), m.group() if is_comment else blank]
        i = m.end()
    code.append(text[i:])
    return "".join(code), "".join(comments)


headers = sorted(p.relative_to(root) for p in root.rglob("*.mq[h45]") if "tools" not in p.parts)
code, comments = {}, {}
for p in headers:
    code[p], comments[p] = split(source(p))
del comments[Path("Core/CSDKErrorCatalog.generated.mqh")]   # the backend's generator writes that file
constants = Path("Core/CSDKConstants.mqh")
history = re.search(r"// v\d+\.\d+\.\d+ .*?(?=#define TMKR_SDK_VERSION)", source(constants), re.S)
if history:                                # the change list
    old = comments[constants]
    gone = re.sub(r"[^\n]", " ", old[history.start():history.end()])
    comments[constants] = old[:history.start()] + gone + old[history.end():]
documents = [Path("README.md")] + sorted(
    p.relative_to(root) for p in (root / "docs").rglob("*.md") if p.name != "PROGRAMMER_OBLIGATIONS.md")
text = {p: source(p) for p in documents}
prose = {p: re.sub(r"(?ms)^[ \t]*```.*?^[ \t]*```", lambda block: re.sub(r"[^\n]", " ", block.group()), t)
         for p, t in text.items()}             # the same without the examples, line for line
check(len(documents) > 10 and len(headers) > 20 and history is not None,
      f"the documents ({len(documents)}), the headers ({len(headers)}) and the change list are read")


def find(pattern, where, flags=0):
    """(path:line, match) of every match of ``pattern`` in ``where``, a dict of path to text."""
    for path, body in where.items():
        for m in re.finditer(pattern, body, flags):
            yield f"{path}:{body.count(chr(10), 0, m.start()) + 1}", m


everywhere = {**text, **comments}

print("1. names")
known = set(re.findall(r"\w+", "\n".join(re.sub(r'"(?:\\.|[^"\\\n])*"', '""', c) for c in code.values())))
# what the documents' own examples declare: class members, functions, variables
examples = "\n".join(m.group(1) for body in text.values() for m in re.finditer(r"```\w*\n(.*?)```", body, re.S))
known |= set(re.findall(r"(?m)^[ \t]*(?:\w+[\s*&]+)+?(\w+)\s*\(", examples))
SDK_NAME = re.compile(
    r"\b(?:SDK_[A-Z][A-Z0-9_]*|ENUM_(?:SDK|TMKR)_\w+|[CIS]?TMKR_\w+|TMR_\w+|(?:TMKR|SDK|Tmr)[A-Z][a-z]\w*|Fire_\w+"
    r"|(?:set|get|is|on|with|create|can|validate|update)_\w+(?=\())")
FILE_NAMES = {"SDK_INTEGRATION_BOOKLET", "TMR_session_", "TMR_killed_"}
unknown = {}
for place, m in find(SDK_NAME, everywhere):
    name = m.group()
    if name in known or name in FILE_NAMES or name in {f.stem for f in headers}:
        continue
    if m.string[m.end():m.end() + 1] == "*" or name.endswith("_"):   # TMR_Is*: a family, so any of it
        if any(k.startswith(name) for k in known):
            continue
    unknown.setdefault(name, []).append(place)
check(not unknown, f"every SDK name exists in the headers ({len(unknown)} do not)",
      [f"{name}: {', '.join(places)}" for name, places in sorted(unknown.items())])
values = {}
for c in code.values():
    for name, value in re.findall(r"(?m)^[ \t]*#define[ \t]+(\w+)[ \t]+(\S+)", c):
        values.setdefault(name, set()).add(value)
printed = [(place, m.group(1), m.group(2))
           for place, m in find(r"(?m)^[ \t]*#define[ \t]+(\w+)[ \t]+(\S+)", text) if m.group(1) in values]
other = [f"{place} {name} {value}, and the headers say {' or '.join(sorted(values[name]))}"
         for place, name, value in printed if value not in values[name] and "<" not in value]
check(len(printed) > 20 and not other, f"a constant a document prints has the headers' value ({len(printed)} read)", other)

print("2. the switch")
# TMKR_SDK_ENABLED is what the headers make of it; nobody defines or removes that one either
wrong = [f"{place} {m.group()}" for place, m in find(r"(?<![\w])SDK_ENABLED\b", {**everywhere, **{
    Path(f"{p} (code)"): c for p, c in code.items()}})]
check(not wrong, f"nothing speaks of a switch SDK_ENABLED ({len(wrong)} places)", wrong)
silent = [str(p) for p in map(Path, ("README.md", "docs/README.md", "docs/QUICK_START.md", "docs/API_REFERENCE.md",
                                     "docs/SDK_INTEGRATION_BOOKLET.md", "docs/INDICATOR_INTEGRATION_CHECKLIST.md"))
          if "TMR_SDK_DISABLED" not in text[p]]
check(not silent, "the documents that tell how to build without the SDK name TMR_SDK_DISABLED", silent)
late = []
for place, m in find(r"```\w*\n(.*?)```", text, re.S):
    lines = [line.strip() for line in m.group(1).split("\n")]
    off = [i for i, line in enumerate(lines) if re.match(r"#define\s+TMR_SDK_DISABLED\b", line)]
    use = [i for i, line in enumerate(lines) if re.match(r"#include\s+<themarketrobo/TheMarketRobo_SDK\.mqh>", line)]
    if off and not (use and off[0] < use[0]):
        late.append(place)
check(not late, "each example defines it before the include", late)

print("3. the reference")
reference = text[Path("docs/API_REFERENCE.md")]


def methods(path, name):
    """The public methods of a class, as its header declares them."""
    start = re.search(rf"\bclass\s+{name}\b[^;{{]*\{{", code[path])
    if not start:
        return []
    depth, i = 1, start.end()
    while depth and i < len(code[path]):
        depth += {"{": 1, "}": -1}.get(code[path][i], 0)
        i += 1
    body, flat, depth = code[path][start.end():i - 1], [], 0
    for c in body:                         # only what stands at the class's own level
        depth -= c == "}"
        if depth == 0:
            flat.append(c)
        depth += c == "{"
    found, public = [], False
    for part in re.split(r"\b(public|protected|private)\s*:", "".join(flat)):
        if part in ("public", "protected", "private"):
            public = part == "public"
        elif public:
            found += re.findall(r"(?:^|[;}\n])\s*(?:[\w*&]+\s+)+[*&]?(\w+)\s*\(", part)
    return sorted({m for m in found if m != name})


base = methods(Path("CTheMarketRobo_Base.mqh"), "CTMKR_RobotBase")
gate = methods(Path("Interfaces/ITMKR_SymbolGate.mqh"), "ITMKR_SymbolGate")
check(len(base) > 20 and gate, f"the public methods are read (base class {len(base)}, symbol gate {len(gate)})")
missing = [m for m in base + gate + ["ITMKR_SymbolGate"] if not re.search(rf"\b{m}\b", reference)]
check(not missing, f"docs/API_REFERENCE.md has each of them ({len(missing)} missing)", missing)
conditions = re.search(r"enum ENUM_TMKR_DEPENDENCY_CONDITION\s*\{([^}]*)\}", code[Path("Models/CConfigField.mqh")])
named = ["".join(w.lower() if n == 0 else w.title() for n, w in enumerate(re.sub(r"^(?:TMKR_)?CONDITION_", "", c).split("_")))
         for c in re.findall(r"\w+", conditions.group(1))]        # CONDITION_NOT_EQUALS: notEquals
schema = json.loads(source(Path("docs/schemas/robot_config_component_schema/v1.json")))
words = schema["definitions"]["dependency"]["properties"]["condition"]["enum"]
check(named == words, "the conditions of a dependsOn are the ones the schema has, in its order",
      [f"the header has {named}, the schema {words}"] if named != words else [])
hides = [place for place, m in find(
    r"SymbolSelect[^\n]*(?:false|[Hh]id|[Rr]emove)|(?:[Hh]id|[Rr]emove)[^\n]*(?:SymbolSelect|Market Watch)", text)]
check(not hides, "no document says that the SDK takes a symbol out of the Market Watch", hides)

print("4. versions")
fixed = [f"{place} {m.group()}" for place, m in find(
    r"(?:TheMarketRobo SDK v|TheMarketRoboSDK/|SDK [Vv]ersion:?\**\s*v?)\d+\.\d+[\d.]*", text)]
check(not fixed, "no document prints one version as the reader's", fixed)

print("5. include paths")
folder = [(place, m.group(1)) for place, m in find(r"#include\s+<([^>\n]*market[^>\n]*)>", everywhere, re.I)]
absent = [f"{place} <{path}>" for place, path in folder
          if not re.fullmatch(r"themarketrobo/(.+)", path)
          or Path(path.split("/", 1)[1]) not in headers]
check(len(folder) > 10 and not absent, f"each of them is a file of the SDK ({len(folder)} read)", absent)

print("6. messages")
LITERAL = r'"((?:\\.|[^"\\\n])*)"'
SPEC = r"%[-+ 0#]*\d*(?:\.\d+)?(?:I64|ll)?[a-zA-Z]"
END = " .)*|"                                  # what a document may leave out at the end of a line
templates, wholes = [], []                     # of each statement: its texts, with any value between them
for c in code.values():
    for statement in re.sub(LITERAL, lambda m: m.group().replace(";", "\1"), c).split(";"):
        for form in {statement, re.sub(rf"\?\s*{LITERAL}\s*:\s*{LITERAL}", "? 0 : 0", statement)}:
            texts = [t.replace('\\"', '"').replace("\1", ";") for t in re.findall(LITERAL, form)]
            wholes.append(re.sub(SPEC, "", "".join(texts)))
            value_last = r"\S*" if texts and not re.search(r'"[\s)]*$', form) else ""
            for n in range(len(texts)):        # a line can begin at any text of the statement
                pieces = re.split(rf"\0|{SPEC}", "\0".join(texts[n:]))
                if len(re.sub(r"^SDK \w+: ", "", pieces[0])) > 7:   # "SDK Info: " alone would take any line
                    pieces[-1] = pieces[-1] if value_last else pieces[-1].rstrip(END)
                    templates.append(re.compile(".*?".join(map(re.escape, pieces)) + value_last, re.S))


def is_printed(line):
    """Whether the headers print ``line``: <…> stands for a value, and … for a part that is left out."""
    line = re.sub(r"^\[TMKR-\d{4}\] (?:TheMarketRobo: )?", "", line)
    if any(t.fullmatch(re.sub(r"<[^>]*>", "0", line)) for t in templates):
        return True
    parts = [p for p in map(str.strip, re.split(r"<[^>]*>|…|\.\.\.", line)) if len(p) > 3]
    return bool(parts) and any(all(p in whole for p in parts) for whole in wholes)


quoted = []
for place, m in find(r"SDK (?:Info|Warning|Error|Debug): +(?=[A-Za-z\[])([^`\"\n]+)|\[TMKR-\d{4}\] ([^`\"\n]+)", text):
    line = m.group().rstrip(END)
    line = re.sub(r"\s*(?:\(themarketrobo\.com/problems/[^)]*\)?|→.*)$", "", line)
    quoted.append((place, line))
for place, m in find(r"[“\"`]([A-Z][^“”\"`\n|]{8,}?)[”\"`]", prose):   # a message quoted without its prefix
    line = m.group(1).rstrip(END)
    if len(line.split()) > 2 and re.search(r"(?i)session|heartbeat|token|key\b|connect|version", line) and not re.match(
            r"\w+\(", line):
        quoted.append((place, line))
strange = [f"{place} {line}" for place, line in quoted if not is_printed(line)]
check(len(quoted) > 5 and not strange, f"each one a document quotes is one the headers print ({len(quoted)} read)", strange)
check(is_printed("SDK Info: Session started. Session ID: 7") and not is_printed("SDK Info: Session went away. Session ID: 7"),
      "a line that the headers do not print is noticed")

print("7. links")


def anchors(body):
    """The #parts of a document, as GitHub makes them from its headings."""
    seen, out = {}, set()
    for heading in re.findall(r"(?m)^#{1,6}[ \t]+(.+?)[ \t]*#*$", re.sub(r"(?ms)^```.*?^```", "", body)):
        slug = re.sub(r"[^\w\- ]", "", re.sub(r"[`*]|\[([^\]]*)\]\([^)]*\)", r"\1", heading).strip().lower()).replace(" ", "-")
        out.add(slug if slug not in seen else f"{slug}-{seen[slug]}")
        seen[slug] = seen.get(slug, 0) + 1
    return out


dead, links = [], 0
for place, m in find(r"\]\(([^)\s]+)\)", prose):
    target = m.group(1)
    if re.match(r"[a-z]+:", target):
        continue
    links += 1
    here = Path(place.rsplit(":", 1)[0])
    path, _, part = target.partition("#")
    file = (root / here.parent / path).resolve() if path else root / here
    if not file.exists() or (part and file.suffix == ".md" and part not in anchors(file.read_text(encoding="utf-8"))):
        dead.append(f"{place} {target}")
check(links > 50 and not dead, f"each one leads somewhere ({links} read)", dead)

print("8. failures")


def number(name):
    return int(next(iter(values[name])))


interval, allowed = number("TMKR_DEFAULT_HEARTBEAT_INTERVAL"), number("TMKR_DEFAULT_MAX_HEARTBEAT_FAILURE_INTERVALS")
retry, grace = number("TMKR_TOKEN_REFRESH_RETRY_SECONDS"), number("TMKR_TOKEN_REFRESH_GRACE_SECONDS")
again, wait = number("TMKR_START_RETRY_SECONDS"), number("TMKR_START_WAIT_SECONDS")
heartbeat = (f"{interval * allowed} seconds", "a heartbeat: when the product leaves")
refresh = (f"every {retry} seconds", "a token refresh: how often it is tried again")
until = (f"{grace} seconds after", "a token refresh: until when")
start = (f"every {again} seconds", "a start without a free session: how often it is tried again")
starts = (f"{wait // 60} minutes", "a start without a free session: how long it waits")
listed = ("TMKR-3001", "a robot whose terminal does not allow the server's address: the code it leaves with")
for path, facts in {
    "docs/api/important-notes.md": (heartbeat, refresh, until, start, starts, listed),
    "docs/API_REFERENCE.md": (heartbeat, refresh, start, starts, listed),
    "docs/api/robot-heartbeat-endpoint-flow.md": (heartbeat,),
    "docs/api/robot-refresh-endpoint-flow.md": (refresh, until),
    "docs/api/robot-start-endpoint-flow.md": (start, starts, listed),
    "docs/SDK_INTEGRATION_BOOKLET.md": (heartbeat, refresh, starts, listed),
    "docs/QUICK_START.md": (heartbeat, start, starts, listed),
}.items():
    lacks = [f"{what} (\"{words}\")" for words, what in facts if words not in " ".join(text[Path(path)].split())]
    check(not lacks, f"{path} says it", lacks)
invented = [f"{place} {m.group()}" for place, m in find(r"(?i)exponential[- ]backoff|circuit breaker|crash_recovery", text)]
check(not invented, "no document names a way to try again that the SDK does not have", invented)

print("9. the agreement")
CONSENT = r"(?i)\bby (?:using|downloading|installing|including|compiling)\b[^.\n]*\b(?:agree|accept|consent|bound|comply)"
consent = [f"{place} {m.group()}" for place, m in find(CONSENT, everywhere)]
check(not consent, f"no document says that using the SDK is consent ({len(consent)} do)", consent)
follows = [str(p) for p in map(Path, ("README.md", "docs/README.md", "docs/SDK_INTEGRATION_BOOKLET.md"))
           if not re.search(r"\]\((?:docs/)?PROGRAMMER_OBLIGATIONS\.md\)[^.]*which the vendor accepted when joining", text[p])]
check(not follows, "the documents that send a vendor to the Programmer Obligations say when they were accepted", follows)

if failures:
    print(f"docs: FAIL — {len(failures)} check(s) failed")
    sys.exit(1)
print("docs: PASS")
PY
