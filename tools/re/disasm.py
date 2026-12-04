#!/usr/bin/env python3
"""Disassemble a function in an AArch64 ELF and annotate string references.

Usage:
  python disasm.py <lib.so> <name-substring> [max-insns]
  python disasm.py <lib.so> --addr 0x1234 --len 200

Symbol lookup uses .dynsym/.symtab. Output mimics objdump with resolved
rodata strings.
"""
import struct
import os
import sys

from capstone import CS_ARCH_ARM64, CS_MODE_ARM, Cs
from capstone.arm64 import ARM64_OP_IMM, ARM64_OP_MEM, ARM64_OP_REG

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from elfdump import read_elf, sections, symbols  # noqa: E402


def string_at(data, secs, addr, maxlen=120):
    for s in secs:
        if s["type"] == 1 and s["flags"] & 0x2 and s["addr"] <= addr < s["addr"] + s["size"]:
            off = s["off"] + (addr - s["addr"])
            end = data.find(b"\x00", off, off + maxlen)
            if end < 0:
                return None
            raw = data[off:end]
            if len(raw) >= 3 and all(32 <= b < 127 for b in raw):
                return raw.decode("ascii")
    return None


def main():
    path = sys.argv[1]
    data, h = read_elf(path)
    secs = sections(data, h)
    syms = symbols(data, secs)
    by_name = {}
    for s in sorted(syms, key=lambda s: -s["size"]):
        by_name.setdefault(s["name"], s)

    total = None
    if sys.argv[2] == "--addr":
        addr = int(sys.argv[3], 16)
        size = int(sys.argv[4], 16) if len(sys.argv) > 4 else 256
        name = f"<{addr:x}>"
    else:
        pat = sys.argv[2].lower()
        exact = pat.startswith("=")
        if exact:
            pat = pat[1:]
        cands = [(n, s) for n, s in by_name.items()
                 if (n.lower() == pat if exact else pat in n.lower())
                 and s["size"] > 0]
        if not cands:
            print("no symbol matches", file=sys.stderr)
            return
        if len(cands) > 1:
            print(f"# {len(cands)} matches, using first:", file=sys.stderr)
            for n, s in cands[:10]:
                print(f"#   0x{s['value']:x} {s['size']:5d} {n}", file=sys.stderr)
        name, sym = cands[0]
        addr, size = sym["value"], sym["size"]
        total = size

    # map vaddr -> file offset via sections
    def off_of(v):
        for s in secs:
            if s["type"] == 1 and s["addr"] <= v < s["addr"] + s["size"]:
                return s["off"] + (v - s["addr"])
        return None

    off = off_of(addr)
    if off is None:
        print("address not in a file-backed section", file=sys.stderr)
        return
    code = data[off:off + size]

    md = Cs(CS_ARCH_ARM64, CS_MODE_ARM)
    md.detail = True

    print(f"# {name}  vaddr=0x{addr:x} size={size}")
    prev_adrp = {}
    lines = 0
    for insn in md.disasm(code, addr):
        ann = ""
        ops = insn.operands
        if ops:
            # ADRP
            if insn.mnemonic == "adrp" and len(ops) == 2 and ops[1].type == ARM64_OP_IMM:
                prev_adrp[ops[0].reg] = ops[1].imm
            elif insn.mnemonic in ("add", "ldr", "str") and len(ops) >= 2:
                for op in ops:
                    if op.type == ARM64_OP_MEM and op.mem.base in prev_adrp:
                        t = prev_adrp[op.mem.base] + op.mem.disp
                        txt = string_at(data, secs, t)
                        if txt:
                            ann = f'  ; "{txt}"'
                        else:
                            ann = f"  ; 0x{t:x}"
                    elif op.type == ARM64_OP_IMM and op.imm > 0x10000:
                        txt = string_at(data, secs, op.imm)
                        if txt:
                            ann = f'  ; "{txt}"'
        print(f"  {insn.address:x}: {insn.mnemonic:<8} {insn.op_str}{ann}")
        lines += 1
        if total and lines >= total:
            break


if __name__ == "__main__":
    main()
