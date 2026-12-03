#!/usr/bin/env python3
"""
Reference implementation + verification of the Testo BLE frame codec.

The frame layout and the startup byte sequences below are taken from
publicly documented sources:

  * developers.testo.dev (Testo SE & Co. KGaA) - documentation under
    the Apache License 2.0 - "testo GATT Profile Integration".
  * github.com/damtro/manifold-558s-ble (MIT) - independent protocol
    notes for the testo 558s, derived from Bluetooth HCI snooping.

Published test vectors used here (session start / subscribe sequences):

  56 00 03 00 00 00 0C 69 02 3E 81
  20 00 00 00 00 00 07 7B
  11 00 00 00 00 00 03 5A

  20 01 00 00 00 00 3A BB
  11 04 00 00 00 00 F2 9A

Frame layout:

  cmd (1) | seq (1) | length (u32 LE) | header CRC16 (2)
          | payload (length - 2)   | payload CRC16 (2)

`length` counts the payload AND the payload CRC. length == 0 means
"no payload", and then no payload CRC is present either.

CRC is CRC-16/MODBUS (reflected poly 0xA001, init 0xFFFF, xorout 0),
stored little-endian.
"""

import sys


# --------------------------------------------------------------------------
# CRC-16/MODBUS
# --------------------------------------------------------------------------
def crc16_modbus(data: bytes) -> int:
    """CRC-16/MODBUS: poly 0xA001 (reflected 0x8005), init 0xFFFF, no final xor."""
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            if crc & 1:
                crc = (crc >> 1) ^ 0xA001
            else:
                crc >>= 1
    return crc & 0xFFFF


def crc16_modbus_self_test() -> bool:
    # Canonical check value for CRC-16/MODBUS.
    return crc16_modbus(b"123456789") == 0x4B37


# --------------------------------------------------------------------------
# Frame codec
# --------------------------------------------------------------------------
CMD_SESSION_START = 0x56
CMD_SESSION_START_ALT = 0x20
CMD_READ_PROPERTY = 0x04
CMD_SUBSCRIBE = 0x11

REPLY_PROPERTY = 0x07
PUSH_MEASUREMENT = 0x10
PUSH_SEQ = 0x80


def build_frame(cmd: int, seq: int, payload: bytes = b"") -> bytes:
    """Build a complete frame for the given command."""
    if len(payload) > 0xFFFF:
        raise ValueError("payload too large")
    body = payload + (crc16_modbus(payload).to_bytes(2, "little") if payload else b"")
    length = len(body)
    header = bytes([cmd & 0xFF, seq & 0xFF]) + length.to_bytes(4, "little")
    return header + crc16_modbus(header).to_bytes(2, "little") + body


def parse_frame(buf: bytes):
    """
    Parse one frame from the front of `buf`.

    Returns (cmd, seq, payload, consumed) or None when more data is needed.
    """
    if len(buf) < 8:
        return None
    cmd = buf[0]
    seq = buf[1]
    length = int.from_bytes(buf[2:6], "little")
    header_crc = int.from_bytes(buf[6:8], "little")
    if crc16_modbus(buf[0:6]) != header_crc:
        raise ValueError("header CRC mismatch")
    if length == 0:
        return cmd, seq, b"", 8
    total = 8 + length
    if len(buf) < total:
        return None
    payload = buf[8:total - 2]
    body_crc = int.from_bytes(buf[total - 2:total], "little")
    if crc16_modbus(payload) != body_crc:
        raise ValueError("payload CRC mismatch")
    return cmd, seq, payload, total


# --------------------------------------------------------------------------
# Measurement payload decoding
# --------------------------------------------------------------------------
def read_u32_le(buf: bytes, off: int) -> int:
    return int.from_bytes(buf[off:off + 4], "little")


def read_f32_le(buf: bytes, off: int) -> float:
    import struct
    return struct.unpack_from("<f", buf, off)[0]


def read_u16_le(buf: bytes, off: int) -> int:
    return int.from_bytes(buf[off:off + 2], "little")


def read_string(buf: bytes, off: int):
    """length (u32 LE) + ASCII bytes. Returns (string, next_offset)."""
    n = read_u32_le(buf, off)
    off += 4
    s = buf[off:off + n].decode("ascii", "replace")
    return s, off + n


STATUS_NO_MEASUREMENT = 0x0800


def decode_measurement_values(payload: bytes):
    """
    Decode a `Measurement.Values` push payload.

    Layout: name | count (u32 LE) | count x [ channel id (u32 LE) |
                                           value (f32 LE) |
                                           status (u16 LE) ]
    """
    name, off = read_string(payload, 0)
    if name != "Measurement.Values":
        return None
    count = read_u32_le(payload, off)
    off += 4
    channels = []
    for _ in range(count):
        if off + 10 > len(payload):
            break
        channel_id = read_u32_le(payload, off)
        value = read_f32_le(payload, off + 4)
        status = read_u16_le(payload, off + 8)
        off += 10
        channels.append({
            "id": channel_id,
            "value": value,
            "status": status,
            "valid": status != STATUS_NO_MEASUREMENT,
        })
    return name, channels


# --------------------------------------------------------------------------
# Verification against the published byte vectors
# --------------------------------------------------------------------------
PUBLISHED_VECTORS = [
    ("56 00 03 00 00 00 0C 69 02 3E 81", CMD_SESSION_START, 0x00, b"\x02"),
    ("20 00 00 00 00 00 07 7B", CMD_SESSION_START_ALT, 0x00, b""),
    ("11 00 00 00 00 00 03 5A", CMD_SUBSCRIBE, 0x00, b""),
    ("20 01 00 00 00 00 3A BB", CMD_SESSION_START_ALT, 0x01, b""),
    ("11 04 00 00 00 00 F2 9A", CMD_SUBSCRIBE, 0x04, b""),
]


def main() -> int:
    failures = []

    print("== CRC-16/MODBUS self-test (check value 0x4B37) ==")
    ok = crc16_modbus_self_test()
    print(f"  crc16(b'123456789') = 0x{crc16_modbus(b'123456789'):04X}  -> {'PASS' if ok else 'FAIL'}")
    if not ok:
        failures.append("CRC check value")

    print()
    print("== Rebuild published startup vectors ==")
    for hexstr, cmd, seq, payload in PUBLISHED_VECTORS:
        expected = bytes.fromhex(hexstr.replace(" ", ""))
        built = build_frame(cmd, seq, payload)
        match = built == expected
        print(f"  {hexstr}")
        print(f"    built : {built.hex(' ').upper()}")
        print(f"    -> {'PASS' if match else 'FAIL'}")
        if not match:
            failures.append(f"vector {hexstr}")

    print()
    print("== Round-trip parse of published vectors ==")
    for hexstr, cmd, seq, payload in PUBLISHED_VECTORS:
        raw = bytes.fromhex(hexstr.replace(" ", ""))
        try:
            got_cmd, got_seq, got_payload, consumed = parse_frame(raw)
            ok = (got_cmd == cmd and got_seq == seq
                  and got_payload == payload and consumed == len(raw))
            print(f"  {hexstr} -> cmd=0x{got_cmd:02X} seq=0x{got_seq:02X} "
                  f"payload={got_payload.hex()} consumed={consumed} "
                  f"-> {'PASS' if ok else 'FAIL'}")
            if not ok:
                failures.append(f"parse {hexstr}")
        except Exception as exc:
            print(f"  {hexstr} -> FAIL ({exc})")
            failures.append(f"parse {hexstr}")

    print()
    print("== Negative tests ==")
    # Corrupted header CRC must be rejected.
    bad = bytearray(bytes.fromhex("1100000000000 35A".replace(" ", "")))
    bad[6] ^= 0xFF
    try:
        parse_frame(bytes(bad))
        print("  corrupted header CRC -> FAIL (accepted)")
        failures.append("header CRC not validated")
    except ValueError as exc:
        print(f"  corrupted header CRC -> PASS (rejected: {exc})")

    # Corrupted payload CRC must be rejected.
    raw = bytearray(build_frame(CMD_SESSION_START, 0x00, b"\x02"))
    raw[-1] ^= 0xFF
    try:
        parse_frame(bytes(raw))
        print("  corrupted payload CRC -> FAIL (accepted)")
        failures.append("payload CRC not validated")
    except ValueError as exc:
        print(f"  corrupted payload CRC -> PASS (rejected: {exc})")

    # Truncated buffer must request more data, not raise.
    raw = build_frame(CMD_SESSION_START, 0x00, b"\x02")
    if parse_frame(raw[:-2]) is None:
        print("  truncated buffer -> PASS (needs more data)")
    else:
        print("  truncated buffer -> FAIL")
        failures.append("truncation handling")

    print()
    print("== Measurement.Values decode ==")
    # Build a synthetic Measurement.Values payload: name + 2 channels.
    name = b"Measurement.Values"
    body = len(name).to_bytes(4, "little") + name
    body += (2).to_bytes(4, "little")
    body += (0x01).to_bytes(4, "little") + (12.5).hex().encode()[:0]  # placeholder
    import struct
    body = len(name).to_bytes(4, "little") + name
    body += (2).to_bytes(4, "little")
    body += (0x01).to_bytes(4, "little") + struct.pack("<f", 12.5) + (0x0000).to_bytes(2, "little")
    body += (0x0F).to_bytes(4, "little") + struct.pack("<f", -3.25) + (0x0800).to_bytes(2, "little")
    decoded = decode_measurement_values(body)
    ok = (decoded is not None and decoded[0] == "Measurement.Values"
          and len(decoded[1]) == 2
          and abs(decoded[1][0]["value"] - 12.5) < 1e-6
          and decoded[1][0]["valid"]
          and abs(decoded[1][1]["value"] + 3.25) < 1e-6
          and not decoded[1][1]["valid"])
    print(f"  decoded: {decoded}")
    print(f"  -> {'PASS' if ok else 'FAIL'}")
    if not ok:
        failures.append("measurement decode")

    print()
    print("== Startup sequence builder (session start + subscribe) ==")
    s1 = build_frame(CMD_SESSION_START, 0x00, b"\x02")
    s2 = build_frame(CMD_SESSION_START_ALT, 0x00)
    s3 = build_frame(CMD_SUBSCRIBE, 0x00)
    print(f"  session start : {s1.hex(' ').upper()}")
    print(f"  session alt   : {s2.hex(' ').upper()}")
    print(f"  subscribe     : {s3.hex(' ').upper()}")
    expected_seq = [s1.hex(), s2.hex(), s3.hex()]
    want = ["5600030000000c69023e81", "2000000000000 77b".replace(" ", ""), "110000000000035a"]
    ok = expected_seq == want
    print(f"  -> {'PASS' if ok else 'FAIL'}")
    if not ok:
        failures.append("startup sequence")

    print()
    if failures:
        print(f"RESULT: FAIL ({len(failures)} failing check(s): {failures})")
        return 1
    print("RESULT: PASS - all checks green")
    return 0


if __name__ == "__main__":
    sys.exit(main())
