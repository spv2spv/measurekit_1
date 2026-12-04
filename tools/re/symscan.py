#!/usr/bin/env python3
"""Crude Itanium C++ name scanner over an nm-style dump.

Extracts identifier chains from mangled names (no full demangling) and
prints either a component inventory or the names matching a keyword.
"""
import re
import sys
from collections import Counter

COMP = re.compile(r"(?<![0-9])(\d{1,3})([A-Za-z_][A-Za-z0-9_]*)")


def components(mangled):
    if not mangled.startswith("_Z"):
        return []
    body = mangled[2:]
    # skip nested-name prefix char 'N'
    out = []
    for m in COMP.finditer(body):
        ln, ident = int(m.group(1)), m.group(2)
        if len(ident) < ln:
            continue
        out.append(ident[:ln])
    return out


def main():
    path = sys.argv[1]
    mode = sys.argv[2] if len(sys.argv) > 2 else "classes"
    arg = sys.argv[3].lower() if len(sys.argv) > 3 else None

    names = []
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            parts = line.rstrip("\n").split(None, 3)
            if len(parts) == 4:
                names.append(parts[3])

    if mode == "names":
        for n in names:
            if arg and arg not in n.lower():
                continue
            print(n)
        return

    if mode == "classes":
        c = Counter()
        for n in names:
            comps = components(n)
            if comps:
                c["::".join(comps[:2])] += 1
        for k, v in c.most_common(120):
            print(f"{v:6d}  {k}")
        return

    if mode == "tokens":
        c = Counter()
        for n in names:
            for t in re.split(r"[^A-Za-z0-9_]+", n):
                if len(t) >= 4:
                    c[t] += 1
        for k, v in c.most_common(int(arg or 200)):
            print(f"{v:6d}  {k}")
        return


if __name__ == "__main__":
    main()
