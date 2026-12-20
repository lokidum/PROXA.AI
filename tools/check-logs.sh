#!/bin/bash
# Log hygiene: no print, NSLog, os_log, Logger, debugPrint, fputs to stderr or
# standard error write in shipping Swift source, except inside #if DEBUG blocks
# or in files named in tools/log-allowlist.txt (one path[count]:reason per line,
# where the optional count pins how many calls the file may hold, so a new call
# in a listed file fails until a person reclassifies it).
# Strings and comments are ignored. Pass --list to print every unlisted call.
set -eu
cd "$(dirname "$0")/.."
exec /usr/bin/python3 -I - "$@" <<'PY'
import os, re, sys

allow = {}
with open("tools/log-allowlist.txt") as handle:
    for number, raw in enumerate(handle, 1):
        line = raw.rstrip("\n")
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        head, colon, reason = line.partition(":")
        match = re.fullmatch(r"([^\s\[\]]+)(?:\[(\d+)\])?", head)
        if not colon or not reason.strip() or not match:
            print(f"log-allowlist.txt line {number}: expected path[count]:reason with a reason")
            sys.exit(1)
        allow[match.group(1)] = (reason.strip(), int(match.group(2)) if match.group(2) else None)

CALL = re.compile(r"(?<![A-Za-z0-9_.])(print|NSLog|os_log|debugPrint|fputs)\s*\(|(?<![A-Za-z0-9_])Logger\s*[(.]|\bstandardError\s*\.\s*write")
STRING = re.compile(r'"(?:\\.|[^"\\])*"')

def strip(line, in_block):
    out, i = [], 0
    while i < len(line):
        if in_block:
            end = line.find("*/", i)
            if end < 0:
                return "".join(out), True
            i, in_block = end + 2, False
        elif line.startswith("/*", i):
            in_block = True
            i += 2
        elif line.startswith("//", i):
            break
        else:
            out.append(line[i]); i += 1
    text = "".join(out)
    return STRING.sub('""', text), in_block

found, used = [], {}
files = []
for root in ("apps/macos", "core"):
    for base, _, names in os.walk(root):
        files += [os.path.join(base, n) for n in names if n.endswith(".swift")]
for path in sorted(files):
    stack, block = [], False   # stack of (debug_condition, negated, in_else)
    for number, raw in enumerate(open(path, encoding="utf-8"), 1):
        line, block = strip(raw.rstrip("\n"), block)
        directive = line.strip()
        if directive.startswith("#if"):
            cond = directive[3:].strip()
            stack.append((bool(re.search(r"\bDEBUG\b", cond)), cond.startswith("!"), False))
            continue
        if directive.startswith("#elseif") or directive.startswith("#else"):
            if stack:
                d, n, _ = stack[-1]
                stack[-1] = (d, n, True)
            continue
        if directive.startswith("#endif"):
            if stack: stack.pop()
            continue
        in_debug = any(d and (n == e) for d, n, e in stack)
        if in_debug:
            continue
        if CALL.search(line):
            if path in allow:
                used[path] = used.get(path, 0) + 1
            else:
                found.append((path, number, raw.strip()))

stale = sorted(set(allow) - set(used))
drift = sorted(p for p, (_, n) in allow.items() if n is not None and p in used and used[p] != n)
missing = sorted(p for p in allow if not os.path.exists(p))
if "--list" in sys.argv:
    for path, number, text in found:
        print(f"{path}:{number}: {text[:110]}")
if found and "--list" not in sys.argv:
    for path, number, text in found:
        print(f"UNLISTED LOG CALL {path}:{number}: {text[:110]}")
for p in missing:
    print(f"log-allowlist.txt names a missing file: {p}")
for p in stale:
    if p not in missing:
        print(f"log-allowlist.txt entry has no log call left, remove it: {p}")
for p in drift:
    print(f"log-allowlist.txt pins {allow[p][1]} calls in {p} but it now has {used[p]}: reclassify the change")
if found or stale or missing or drift:
    sys.exit(1)
print(f"Log hygiene: {len(files)} Swift files, 0 unlisted log calls outside DEBUG, {len(allow)} allow-listed files")
PY
