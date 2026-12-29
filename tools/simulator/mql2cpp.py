#!/usr/bin/env python3
"""Translate the SDK's headers into one C++ file, so a test can run them without MetaTrader.

MQL reads like C++ with four differences that matter here: a method is called through a
pointer with `.`, a class's `[]` applies through a pointer, `T name[]` is a growing array,
and a file may use what a later file declares. clang++ resolves the includes and the
`#ifdef __MQL4__` / `__MQL5__` regions first; this script then rewrites the first three and
puts every declaration before every function body. A construct it does not know shows up as
a C++ compile error. The language and the terminal themselves are in terminal.hpp.

    mql2cpp.py <sdk root> <4|5> [--dll] > sdk.cpp

Without --dll it is the build of a robot that defines TMKR_NO_WININET. With it the SDK keeps the
transport through wininet.dll, an indicator's only one.
"""
import re
import subprocess
import sys
import tempfile
from pathlib import Path

TOKEN = re.compile(
    r"""\s+|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[A-Za-z_]\w*"""
    r"""|0[xX][0-9a-fA-F]+|\d+\.?\d*(?:[eE][+-]?\d+)?|\.\d+"""
    r"""|<<=|>>=|::|->|\+\+|--|[-+*/%&|^=!<>]=|&&|\|\||<<|>>|.""", re.S)
IDENT = re.compile(r"[A-Za-z_]\w*$")
TERMINAL_CLASSES = {"CObject", "CArrayObj", "CArrayString"}


def preprocess(root, dialect, dll):
    """The SDK as one file of one dialect, without the terminal's own `#include <...>` library."""
    with tempfile.TemporaryDirectory() as tmp:
        for path in root.rglob("*.mqh"):
            out = Path(tmp) / path.relative_to(root)
            out.parent.mkdir(parents=True, exist_ok=True)
            text = path.read_text(encoding="utf-8", errors="replace")
            text = re.sub(r'(?ms)^[ \t]*#import[ \t]+".*?^[ \t]*#import[ \t]*$', "", text)   # terminal.hpp has them
            text = re.sub(r"(?m)^[ \t]*#(?:property|include[ \t]*<).*$", "", text)
            out.write_text("#pragma once\n" + text, encoding="utf-8")   # MetaEditor includes a file once
        run = subprocess.run(
            ["clang++", "-E", "-P", "-undef", "-nostdinc", "-x", "c++", "-w", f"-D__MQL{dialect}__",
             *([] if dll else ["-DTMKR_NO_WININET"]), str(Path(tmp) / "TheMarketRobo_SDK.mqh")],
            capture_output=True, text=True)
        if run.returncode:
            sys.exit(run.stderr)
        return run.stdout


def solid(tokens):
    return [t for t in tokens if not t.isspace()]


def top_level(tokens):
    """Yield (kind, tokens) for each top-level item: a type, a function or a declaration."""
    item, depth, parens, assigned = [], 0, 0, False
    for tok in tokens:
        if not item and tok.isspace():
            continue
        item.append(tok)
        assigned |= tok == "=" and not depth and not parens     # `T a[] = {...};`, not a default argument
        parens += (tok == "(") - (tok == ")")
        depth += (tok == "{") - (tok == "}")
        if depth or parens:
            continue
        head = solid(item)
        is_type = head[0] in ("class", "struct", "enum")
        if tok == ";":
            yield ("enum" if head[0] == "enum" else "type" if is_type and "{" in head else "decl"), item
            item, assigned = [], False
        elif tok == "}" and not is_type and not assigned:
            yield "function", item
            item, assigned = [], False
    if solid(item):
        sys.exit("unterminated item: " + "".join(item)[:200])


def pointers(tokens, classes):
    """Names declared `Class* name`, `Class *name` or `Class* Owner::name(`."""
    names, toks = set(), solid(tokens)
    for i, tok in enumerate(toks):
        if tok not in classes or i + 2 >= len(toks) or toks[i + 1] != "*":
            continue
        j = i + 2
        while toks[j] == "const":
            j += 1
        while IDENT.match(toks[j]) and toks[j + 1] == "::":
            j += 2
        if IDENT.match(toks[j]):
            names.add(toks[j])
    return names


def objects(tokens, classes):
    """Names declared `Class name` or `Class &name` (a value or a reference, never a pointer)."""
    names, toks = set(), solid(tokens)
    for i, tok in enumerate(toks[:-2]):
        if tok in classes:
            j = i + 2 if toks[i + 1] == "&" else i + 1
            if IDENT.match(toks[j]) and toks[j + 1] in (";", ",", ")", "=", "(", "["):
                names.add(toks[j])
    return names


def value_arrays(tokens, classes):
    """Names declared `Struct name[]` or `Struct &name[]`: arrays whose elements are values."""
    toks = solid(tokens)
    return {toks[j] for i, tok in enumerate(toks[:-3]) if tok in classes
            for j in [i + 2 if toks[i + 1] == "&" else i + 1] if IDENT.match(toks[j]) and toks[j + 1] == "["}


def rewrite(tokens, classes, members, reference_args):
    """`.` to `->`, `p[i]` to `(*p)[i]` and `T a[]` to `MqlArray<T> a`, in one item."""
    local_ptr = pointers(tokens, classes)
    local_obj = objects(tokens, classes) - local_ptr
    of_values = value_arrays(tokens, classes)
    toks = list(tokens)
    index = [i for i, t in enumerate(toks) if not t.isspace()]      # positions of the solid tokens

    def is_pointer(k):
        name = toks[index[k]]
        if k > 0 and toks[index[k - 1]] in (".", "->"):
            return name in members
        return name in local_ptr or (name in members and name not in local_obj)

    def opening(k, close, open_):
        depth = 0
        while k >= 0:
            tok = toks[index[k]]
            depth += (tok == close) - (tok == open_)
            if depth == 0:
                return k
            k -= 1
        return -1

    # `.` after a pointer, a call that returns one, or an element of one
    for k in range(1, len(index)):
        if toks[index[k]] != ".":
            continue
        prev = toks[index[k - 1]]
        if IDENT.match(prev):
            arrow = prev == "this" or is_pointer(k - 1)
        elif prev == ")":
            start = opening(k - 1, ")", "(")
            arrow = start > 0 and is_pointer(start - 1)
        elif prev == "]":
            start = opening(k - 1, "]", "[")
            arrow = toks[index[start - 1]] not in of_values      # else a JSON node or an array of pointers
        else:
            arrow = False
        if arrow:
            toks[index[k]] = "->"

    # Arguments that hand a pointer to a reference parameter
    for k in range(len(index) - 1):
        refs = reference_args.get(toks[index[k]])
        if not refs or toks[index[k + 1]] != "(" or (k and toks[index[k - 1]] == "::"):
            continue
        depth, arg, start, j = 0, 0, k + 2, k + 1
        while j < len(index):
            tok = toks[index[j]]
            depth += (tok in "([{") - (tok in ")]}")
            if (tok == "," and depth == 1) or depth == 0:
                if arg in refs and IDENT.match(toks[index[j - 1]]) and is_pointer(j - 1) and \
                        toks[index[start]] != "const" and toks[index[start]] not in classes:
                    toks[index[start]] = "*" + toks[index[start]]
                arg, start = arg + 1, j + 1
            if depth == 0:
                break
            j += 1

    # `p[...]` through a pointer
    for k in range(len(index) - 1):
        if toks[index[k + 1]] == "[" and IDENT.match(toks[index[k]].lstrip("*")) and is_pointer(k) \
                and toks[index[k + 2]] != "]":
            start = k
            while start > 1 and toks[index[start - 1]] in (".", "->"):
                start -= 2
            toks[index[start]] = "(*" + toks[index[start]]
            toks[index[k]] += ")"

    # Arrays: `T name[]`, `const T &name[]`, `T name[N]`, `T name[N] = {...}`, `T name[N][N] = {...}`
    for k in range(1, len(index) - 2):
        if toks[index[k + 1]] != "[" or not IDENT.match(toks[index[k]]) or toks[index[k]] == "operator":
            continue
        before = k - 1
        if toks[index[before]] == "&":
            before -= 1
        star = toks[index[before]] == "*"
        if star:
            before -= 1
        type_name = toks[index[before]]
        if not IDENT.match(type_name) or type_name in ("return", "delete", "new", "case", "else") or \
                (star and type_name not in classes):
            continue
        close, size, element = k + 2, "", type_name + ("*" if star else "")
        while toks[index[close]] != "]":
            size += toks[index[close]]
            close += 1
        if toks[index[close + 1]] == "[":
            last = next(j for j in range(close + 2, len(index)) if toks[index[j]] == "]")
            if toks[index[last + 1]] == "=":
                close, element, size = last, f"MqlArray<{element}>", ""       # its values give both sizes
        if size and toks[index[close + 1]] == "=" and toks[index[close + 2]] == "{":
            end = close + 2
            depth = 1
            while depth:
                end += 1
                depth += (toks[index[end]] == "{") - (toks[index[end]] == "}")
            toks[index[close + 2]] = f"{{MqlSize({size}), {{"                  # the list can be shorter than that
            toks[index[end]] = "}}"
            size = ""
        toks[index[before]] = f"MqlArray<{element}>"
        if star:
            toks[index[before + 1]] = ""
        for j in range(k + 1, close + 1):
            toks[index[j]] = ""
        if size:
            toks[index[k]] += f"{{MqlSize({size})}}"
    return [t + "_s" if t.startswith('"') else t for t in toks]


def without_defaults(function):
    """A function whose prototype already has its default arguments, without them."""
    out, depth, skip = [], 0, False
    for i, tok in enumerate(function):
        if tok == "{" and depth == 0:
            return out + function[i:]
        depth += (tok == "(") - (tok == ")")
        skip = depth > 0 and (tok == "=" or skip) and not (tok == "," and depth == 1)
        if not skip:
            out.append(tok)
    return out


def reference_parameters(items, classes):
    """{function: the positions of its `Class &name` parameters}."""
    found = {}
    for _, tokens in items:
        toks = solid(tokens)
        for i, tok in enumerate(toks[:-1]):
            if toks[i + 1] != "(" or not IDENT.match(tok):
                continue
            depth, arg, refs = 0, 0, set()
            for j in range(i + 1, len(toks)):
                depth += (toks[j] == "(") - (toks[j] == ")")
                if depth == 0:
                    break
                if toks[j] == "," and depth == 1:
                    arg += 1
                if toks[j] == "&" and toks[j - 1] in classes and IDENT.match(toks[j + 1]) and toks[j + 2] != "[":
                    refs.add(arg)
            if refs:
                found.setdefault(tok, set()).update(refs)
    return found


def translate(root, dialect, dll):
    tokens = TOKEN.findall(preprocess(root, dialect, dll))
    toks = solid(tokens)
    classes = TERMINAL_CLASSES | {toks[i + 1] for i, t in enumerate(toks) if t in ("class", "struct")}
    items = list(top_level(tokens))
    members = set()      # members, globals and methods that are, or return, a pointer
    for kind, item in items:
        head = solid(item)
        if kind in ("type", "decl"):
            members |= pointers(item, classes)
        elif "::" in head[:head.index("{")]:
            members |= pointers(head[:head.index("(")] + [";"], classes)
    refs = reference_parameters(items, classes)
    out = {"enum": [], "prototype": [], "type": [], "decl": [], "function": []}    # a type's methods call functions
    for kind, item in items:
        text = "".join(rewrite(item, classes, members, refs))
        if kind == "function":
            head = solid(TOKEN.findall(text))
            head = head[:head.index("{")]
            if "::" not in head:
                out["prototype"].append(" ".join(head) + ";")
                text = "".join(without_defaults(TOKEN.findall(text)))
        out[kind].append(re.sub(r"\)(\s*const)?\s*=\s*NULL\s*;", r")\1 = 0;", text))   # a pure virtual method
    forward = [f"class {c};" for c in sorted(classes - TERMINAL_CLASSES)]
    return "\n".join(forward + [text for kind in out for text in out[kind]])


if __name__ == "__main__":
    print(translate(Path(sys.argv[1]), sys.argv[2], "--dll" in sys.argv[3:]))
