#!/usr/bin/env python3
"""Find ASCII needles in a binary and dump surrounding bytes.

Usage:
  python carve.py <file> <needle> [context=128] [limit=20]
"""
import sys


def hexdump(data, base, start, end):
    for off in range(start, end, 16):
        chunk = data[off:min(off + 16, end)]
        hexs = " ".join(f"{b:02x}" for b in chunk)
        text = "".join(chr(b) if 32 <= b < 127 else "." for b in chunk)
        print(f"{base + off:08x}  {hexs:<47}  {text}")


def main():
    path, needle = sys.argv[1], sys.argv[2].encode()
    ctx = int(sys.argv[3]) if len(sys.argv) > 3 else 128
    limit = int(sys.argv[4]) if len(sys.argv) > 4 else 20
    with open(path, "rb") as f:
        data = f.read()
    n = 0
    start = 0
    while n < limit:
        i = data.find(needle, start)
        if i < 0:
            break
        n += 1
        print(f"\n=== #{n} at 0x{i:x} (file off) ===")
        a = max(0, i - ctx)
        b = min(len(data), i + len(needle) + ctx)
        hexdump(data, 0, a, b)
        start = i + 1
    print(f"\n# {n} matches")


if __name__ == "__main__":
    main()
