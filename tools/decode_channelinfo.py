#!/usr/bin/env python3
"""Декодер payload'а SACP-свойства `Measurement.Channels`.

Формат восстановлен из `libembedded_datatypes_1_1.so`
(`serializeChannelInfoCollection` 0xa754, `deserializeChannelInfoCollection` 0xa7c8,
`serializeChannelInfo` 0xa5d8, `deserializeChannelInfo` 0xa67c, `sizeofChannelInfo` 0xa71c).

Раскладка (little-endian, если прибор не согласовал обратный порядок):

  collection: u8  header          (счётчик устройств/версия — не расшифровано)
              u32 count
              count x record
  record:     u32 id
              u32 materialNumber
              u64 serialNumber
              u32 field1Len | char field1[field1Len]   (буфер 15 байт)
              u32 field2Len | char field2[field2Len]   (буфер 41 байт)
              u8  role
              u64 value
  размер записи = 33 + field1Len + field2Len

Что именно в field1/field2 — имя канала или единица — по бинарнику однозначно не
установлено: имена ограничены 15 байтами, второе поле — 41. Судя по длине имён
вроде `CalcTemperatureEv`, имя, скорее всего, во втором поле, а единица — в первом;
проверяется одним живым кадром.

Usage:
  python tools/decode_channelinfo.py 0102000000...
  python tools/decode_channelinfo.py --selftest
"""
import struct
import sys


def decode(data: bytes) -> dict:
    if len(data) < 5:
        raise ValueError(f"too short: {len(data)}")
    head = data[0]
    (count,) = struct.unpack_from("<I", data, 1)
    out = {"header": head, "count": count, "channels": []}
    off = 5
    for i in range(count):
        if off + 16 > len(data):
            raise ValueError(f"truncated at record {i}")
        cid, material, serial = struct.unpack_from("<IIQ", data, off)
        off += 16
        (l1,) = struct.unpack_from("<I", data, off)
        off += 4
        if l1 > 15 or off + l1 > len(data):
            raise ValueError(f"bad field1Len {l1} in record {i}")
        f1 = data[off:off + l1].decode("latin-1")
        off += l1
        (l2,) = struct.unpack_from("<I", data, off)
        off += 4
        if l2 > 41 or off + l2 > len(data):
            raise ValueError(f"bad field2Len {l2} in record {i}")
        f2 = data[off:off + l2].decode("latin-1")
        off += l2
        if off + 9 > len(data):
            raise ValueError(f"truncated tail of record {i}")
        role = data[off]
        (value,) = struct.unpack_from("<Q", data, off + 1)
        off += 9
        out["channels"].append({
            "id": cid,
            "id_hex": f"0x{cid:02x}",
            "materialNumber": material,
            "serialNumber": serial,
            "field1": f1,
            "field2": f2,
            "role": role,
            "value": value,
        })
    out["trailing"] = len(data) - off
    return out


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    if sys.argv[1] == "--selftest":
        # запись: id=3 mat=0x560 serial=1234567 "C" "T1" role=2 value=0
        rec = struct.pack("<IIQ", 3, 0x560, 1234567)
        rec += struct.pack("<I", 2) + b"\xb0C"      # "°C" в latin-1
        rec += struct.pack("<I", 2) + b"T1"
        rec += bytes([2]) + struct.pack("<Q", 0)
        blob = bytes([1]) + struct.pack("<I", 1) + rec
        doc = decode(blob)
        assert doc["channels"][0]["id"] == 3, doc
        assert doc["channels"][0]["field2"] == "T1", doc
        assert doc["trailing"] == 0, doc
        print(f"selftest OK ({len(blob)} bytes): {doc}")
        return

    raw = "".join(sys.argv[1].split()).replace("0x", "")
    doc = decode(bytes.fromhex(raw))
    for c in doc["channels"]:
        print(f'{c["id_hex"]:>6}  {c["field2"] or c["field1"]:<20} '
              f'serial={c["serialNumber"]:<10} mat=0x{c["materialNumber"]:04x} '
              f'role={c["role"]}  f1="{c["field1"]}" f2="{c["field2"]}"')
    if doc["trailing"]:
        print(f"warning: {doc['trailing']} trailing bytes")


if __name__ == "__main__":
    main()
