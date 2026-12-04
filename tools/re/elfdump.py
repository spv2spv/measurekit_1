#!/usr/bin/env python3
"""Minimal ELF (64-bit LE, AArch64) symbol/section dumper.

Usage:
  python elfdump.py <lib.so> symbols [substring ...]
  python elfdump.py <lib.so> sections
  python elfdump.py <lib.so> strings <minlen>   # cheap rodata strings

No external deps. Reads .symtab/.dynsym straight from section headers.
"""
import struct
import sys


def read_elf(path):
    with open(path, "rb") as f:
        data = f.read()
    if data[:4] != b"\x7fELF":
        raise SystemExit("not an ELF")
    if data[4] != 2:
        raise SystemExit(f"only ELF64 supported (ei_class={data[4]})")
    if data[5] != 1:
        raise SystemExit("only little-endian supported")
    hdr = struct.unpack_from("<16sHHIQQQIHHHHHH", data, 0)
    (_, e_type, e_machine, _, _, _, e_shoff, _, _, _, _,
     e_shentsize, e_shnum, e_shstrndx) = hdr
    return data, dict(type=e_type, machine=e_machine, shoff=e_shoff,
                      shentsize=e_shentsize, shnum=e_shnum,
                      shstrndx=e_shstrndx)


def sections(data, h):
    out = []
    for i in range(h["shnum"]):
        off = h["shoff"] + i * h["shentsize"]
        (name, stype, flags, addr, offset, size, link, info, align,
         entsize) = struct.unpack_from("<IIQQQQIIQQ", data, off)
        out.append(dict(idx=i, name_off=name, type=stype, flags=flags,
                        addr=addr, off=offset, size=size, link=link,
                        info=info, align=align, entsize=entsize))
    shstr = out[h["shstrndx"]]
    base = shstr["off"]

    def name_at(o):
        end = data.index(b"\x00", base + o)
        return data[base + o:end].decode("utf-8", "replace")

    for s in out:
        s["name"] = name_at(s["name_off"])
    return out


def symbols(data, secs):
    result = []
    for s in secs:
        if s["type"] not in (2, 11):  # SYMTAB, DYNSYM
            continue
        strtab = secs[s["link"]]
        n = s["size"] // 24
        for i in range(n):
            off = s["off"] + i * 24
            st_name, st_info, st_other, st_shndx, st_value, st_size = \
                struct.unpack_from("<IBBHQQ", data, off)
            if st_name == 0 and st_value == 0:
                continue
            base = strtab["off"]
            end = data.index(b"\x00", base + st_name)
            nm = data[base + st_name:end].decode("utf-8", "replace")
            result.append(dict(name=nm,
                               bind=st_info >> 4,
                               symtype=st_info & 0xF,
                               shndx=st_shndx,
                               value=st_value,
                               size=st_size,
                               table=s["name"]))
    return result


def section_of(secs, shndx):
    for s in secs:
        if s["idx"] == shndx:
            return s["name"]
    return f"<{shndx}>"


def main():
    argv = sys.argv[1:]
    out_path = None
    if "--out" in argv:
        i = argv.index("--out")
        out_path = argv[i + 1]
        del argv[i:i + 2]
    if out_path:
        sys.stdout = open(out_path, "w", encoding="utf-8", errors="replace")
    if len(argv) < 2:
        raise SystemExit(__doc__)
    path, cmd = argv[0], argv[1]
    data, h = read_elf(path)
    secs = sections(data, h)

    if cmd == "sections":
        for s in secs:
            print(f"{s['idx']:3d} {s['name']:<24} type={s['type']:<3} "
                  f"addr=0x{s['addr']:08x} off=0x{s['off']:08x} "
                  f"size=0x{s['size']:x} entsize={s['entsize']}")
        return

    if cmd == "symbols":
        pats = [p.lower() for p in argv[2:]]
        syms = symbols(data, secs)
        print(f"# {len(syms)} symbols", file=sys.stderr)
        for s in syms:
            if pats and not any(p in s["name"].lower() for p in pats):
                continue
            print(f"0x{s['value']:016x} {s['size']:6d} "
                  f"{section_of(secs, s['shndx']):<18} {s['name']}")
        return

    if cmd == "strings":
        minlen = int(argv[2]) if len(argv) > 2 else 5
        pats = [p.lower() for p in argv[3:]]
        for s in secs:
            if s["type"] != 1 or not (s["flags"] & 0x2):  # PROGBITS, ALLOC
                continue
            blob = data[s["off"]:s["off"] + s["size"]]
            cur = bytearray()
            for b in blob:
                if 32 <= b < 127:
                    cur.append(b)
                else:
                    if len(cur) >= minlen:
                        txt = cur.decode("ascii")
                        if not pats or any(p in txt.lower() for p in pats):
                            print(txt)
                    cur.clear()
        return

    raise SystemExit(f"unknown command {cmd}")


if __name__ == "__main__":
    main()
