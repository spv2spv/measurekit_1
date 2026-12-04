#!/usr/bin/env python3
"""Find symbols matching a pattern across a directory of ELF libraries.

Usage: python findsym.py <dir> <pattern> [--defined-only]
"""
import os
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from elfdump import read_elf, sections, symbols, section_of  # noqa: E402


def main():
    d, pat = sys.argv[1], sys.argv[2].lower()
    defined_only = "--defined-only" in sys.argv
    paths = []
    for root, _, files in os.walk(d):
        for fn in files:
            if fn.endswith(".so"):
                paths.append(os.path.join(root, fn))
    for path in sorted(paths):
        fn = os.path.basename(path)
        try:
            data, h = read_elf(path)
            secs = sections(data, h)
            syms = symbols(data, secs)
        except SystemExit as e:
            print(f"{fn}: {e}")
            continue
        except Exception as e:  # noqa: BLE001
            print(f"{fn}: parse error {e}")
            continue
        hits = [s for s in syms if pat in s["name"].lower()
                and (not defined_only or s["shndx"] != 0)]
        if hits:
            print(f"== {fn} ({len(hits)}) ==")
            for s in hits[:40]:
                print(f"  0x{s['value']:x} {s['size']:5d} "
                      f"{section_of(secs, s['shndx']):<12} {s['name']}")


if __name__ == "__main__":
    main()
