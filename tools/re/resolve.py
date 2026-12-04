#!/usr/bin/env python3
"""Resolve pointer slots (GOT / .data.rel.ro) to their relocation targets.

Usage:
  python resolve.py <lib.so> 0x1cbd50 [0x1cbd58 ...]
  python resolve.py <lib.so> --around 0x1cb000 0x100   # dump slots region

Prints target vaddr, section, and a short hexdump/ASCII at the target.
"""
import struct
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from elfdump import read_elf, sections  # noqa: E402

R_AARCH64_RELATIVE = 1027
R_AARCH64_GLOB_DAT = 1025
R_AARCH64_ABS64 = 257


def load_rels(data, secs):
    rels = {}
    for s in secs:
        if s["type"] != 4:  # SHT_RELA
            continue
        for i in range(s["size"] // 24):
            off = s["off"] + i * 24
            r_offset, r_info, r_addend = struct.unpack_from("<QQq", data, off)
            r_type = r_info & 0xFFFFFFFF
            r_sym = r_info >> 32
            rels.setdefault(r_offset, (r_type, r_addend, r_sym))
    return rels


def dynsyms(data, secs):
    out = []
    for s in secs:
        if s["type"] != 11:
            continue
        strtab = secs[s["link"]]
        for i in range(s["size"] // 24):
            off = s["off"] + i * 24
            st_name, st_info, st_other, st_shndx, st_value, st_size = struct.unpack_from(
                "<IBBHQQ", data, off)
            base = strtab["off"]
            end = data.index(b"\x00", base + st_name) if st_name else base
            nm = data[base + st_name:end].decode("utf-8", "replace")
            out.append((nm, st_shndx, st_value, st_size))
        break
    return out


def sec_for(secs, vaddr):
    for s in secs:
        if s["type"] == 1 and s["flags"] & 0x2 and s["addr"] <= vaddr < s["addr"] + s["size"]:
            return s
    return None


def read_at(data, secs, vaddr, n=32):
    s = sec_for(secs, vaddr)
    if not s:
        return None
    off = s["off"] + (vaddr - s["addr"])
    return data[off:off + n], s["name"]


def dump(chunk, base):
    for i in range(0, len(chunk), 16):
        c = chunk[i:i + 16]
        print(f"  {base + i:#010x}  {' '.join(f'{b:02x}' for b in c):<47}  "
              f"{''.join(chr(b) if 32 <= b < 127 else '.' for b in c)}")


def main():
    path = sys.argv[1]
    data, h = read_elf(path)
    secs = sections(data, h)
    rels = load_rels(data, secs)
    syms = dynsyms(data, secs)

    addrs = []
    if sys.argv[2] == "--scan":
        pat = sys.argv[3].lower()
        for slot, (rtype, addend, rsym) in sorted(rels.items()):
            if rsym and rsym < len(syms) and pat in syms[rsym][0].lower():
                nm = syms[rsym][0]
                print(f"{slot:#010x}: rel type={rtype} sym='{nm}'")
        return
    if sys.argv[2] == "--around":
        base = int(sys.argv[3], 16)
        n = int(sys.argv[4], 0) if len(sys.argv) > 4 else 0x100
        for a in range(base, base + n, 8):
            addrs.append(a)
    else:
        addrs = [int(a, 16) for a in sys.argv[2:]]

    for a in addrs:
        rel = rels.get(a)
        if not rel:
            print(f"{a:#010x}: no relocation")
            continue
        rtype, addend, rsym = rel
        if rsym and rsym < len(syms):
            nm, shndx, val, sz = syms[rsym]
            print(f"{a:#010x}: rel type={rtype} sym={rsym} '{nm}' "
                  f"shndx={shndx} value={val:#x} size={sz}")
            if val:
                addend = val
            else:
                continue
        chunk = read_at(data, secs, addend, 48)
        if not chunk:
            print(f"{a:#010x}: rel type={rtype} -> {addend:#x} (not file-backed)")
            continue
        blob, sname = chunk
        print(f"{a:#010x}: rel type={rtype} -> {addend:#010x} [{sname}]")
        dump(blob, addend)


if __name__ == "__main__":
    main()
