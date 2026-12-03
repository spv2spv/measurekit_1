#!/usr/bin/env python3
"""Generate the application icon of MeasureKit.

The script writes a 1024x1024 PNG file with the standard library only
(`struct`, `zlib` and `math`). The PNG is written by hand: the chunks
`IHDR`, `IDAT` and `IEND` are assembled and the raw image is compressed with
zlib, every scanline uses the filter type 0.

The mark is an abstract, neutral sign that shows no brand of any vendor: a
square with a blue gradient and three white bars that stand for the channels
of a measuring instrument.

Usage:

    python tools/make_icon.py [output.png]

Without an argument the icon is written to

    App/MeasureKitApp/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png

The image is a full square without an alpha channel, as the App Store demands
for the icon of an application. The system applies the rounded mask itself.
"""

from __future__ import annotations

import math
import os
import struct
import sys
import zlib

# --- geometry ---------------------------------------------------------------

SIZE = 1024
CORNER_RADIUS = 228.0

BAR_WIDTH = 118.0
BAR_RADIUS = BAR_WIDTH / 2.0
BASELINE = 748.0

# (centre of the bar, height of the bar)
BARS = (
    (316.0, 252.0),
    (512.0, 428.0),
    (708.0, 188.0),
)

# --- colours ----------------------------------------------------------------

GRADIENT_START = (0x38, 0x8C, 0xFF)  # light blue
GRADIENT_END = (0x08, 0x38, 0xA4)  # deep blue
BAR_COLOR = (0xFF, 0xFF, 0xFF)  # white


def clamp(value: float, low: float = 0.0, high: float = 1.0) -> float:
    """Restricts a value to the given interval."""
    if value < low:
        return low
    if value > high:
        return high
    return value


def sd_round_rect(
    px: float, py: float, cx: float, cy: float, half_w: float, half_h: float, radius: float
) -> float:
    """Signed distance of a point to a rounded rectangle.

    The distance is negative inside the shape and positive outside.
    """
    qx = abs(px - cx) - (half_w - radius)
    qy = abs(py - cy) - (half_h - radius)
    outside = math.hypot(max(qx, 0.0), max(qy, 0.0))
    inside = min(max(qx, qy), 0.0)
    return outside + inside - radius


def coverage(distance: float) -> float:
    """Turns a signed distance into an anti-aliased coverage in [0, 1]."""
    return clamp(0.5 - distance)


def render() -> bytearray:
    """Renders the icon and returns the raw RGB bytes, row by row."""
    pixels = bytearray(SIZE * SIZE * 3)

    # The gradient runs from the upper left to the lower right.
    direction_x, direction_y = 0.35, 0.65
    span = direction_x * SIZE + direction_y * SIZE

    for y in range(SIZE):
        py = y + 0.5
        row = y * SIZE * 3

        for x in range(SIZE):
            px = x + 0.5

            position = clamp((px * direction_x + py * direction_y) / span)
            red = int(round(GRADIENT_START[0] + (GRADIENT_END[0] - GRADIENT_START[0]) * position))
            green = int(round(GRADIENT_START[1] + (GRADIENT_END[1] - GRADIENT_START[1]) * position))
            blue = int(round(GRADIENT_START[2] + (GRADIENT_END[2] - GRADIENT_START[2]) * position))

            # The three white measurement bars.
            for centre_x, height in BARS:
                bar_distance = sd_round_rect(
                    px,
                    py,
                    centre_x,
                    BASELINE - height / 2.0,
                    BAR_WIDTH / 2.0,
                    height / 2.0,
                    BAR_RADIUS,
                )
                bar_alpha = coverage(bar_distance)
                if bar_alpha > 0.0:
                    red = int(round(red + (BAR_COLOR[0] - red) * bar_alpha))
                    green = int(round(green + (BAR_COLOR[1] - green) * bar_alpha))
                    blue = int(round(blue + (BAR_COLOR[2] - blue) * bar_alpha))

            offset = row + x * 3
            pixels[offset] = red
            pixels[offset + 1] = green
            pixels[offset + 2] = blue

    return pixels


def png_chunk(tag: bytes, data: bytes) -> bytes:
    """Builds one PNG chunk with its length and its checksum."""
    return (
        struct.pack(">I", len(data))
        + tag
        + data
        + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    )


def write_png(path: str, pixels: bytearray, width: int, height: int) -> None:
    """Writes the raw image as an opaque PNG file."""
    stride = width * 3
    raw = bytearray()
    for y in range(height):
        raw.append(0)  # filter type 0
        raw += pixels[y * stride : (y + 1) * stride]

    # Colour type 2 is truecolour RGB without an alpha channel.
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", header)
        + png_chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + png_chunk(b"IEND", b"")
    )

    directory = os.path.dirname(path)
    if directory:
        os.makedirs(directory, exist_ok=True)

    with open(path, "wb") as handle:
        handle.write(png)


def default_output_path() -> str:
    """The path of the icon inside the asset catalog."""
    repository = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    return os.path.join(
        repository,
        "App",
        "MeasureKitApp",
        "Resources",
        "Assets.xcassets",
        "AppIcon.appiconset",
        "AppIcon-1024.png",
    )


def main(argv: list[str]) -> int:
    output = argv[1] if len(argv) > 1 else default_output_path()

    print("Rendering the MeasureKit icon ...")
    pixels = render()
    write_png(output, pixels, SIZE, SIZE)

    size = os.path.getsize(output)
    print("Wrote {0} ({1} bytes, {2}x{3})".format(output, size, SIZE, SIZE))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
