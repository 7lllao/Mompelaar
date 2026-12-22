# --- Module Summary ---
# What: The cup on a string as shapes and colours, and the phone page's home-screen icons (192 and 512 px PNG).
# Connects to: app_icoon.py (the Mac icon uses the same drawing), resources/telefoon/manifest.webmanifest and sw.js.
# Phase: 16 — cup instead of microphone 2026-12-22 (phase 10 base 2026-12-16).
# Decisions: B23/B33; standard library only (zlib), colours of the approved strip (B14), maskable-safe centre on the phone.
from math import cos, hypot, radians, sin
from pathlib import Path
import struct
import zlib

ROOT = Path(__file__).resolve().parents[1]
FOREST, RIM, CORAL = (0x20, 0x3c, 0x31), (0x33, 0x54, 0x42), (0xff, 0x87, 0x57)
LIME, CREAM, INK = (0xdb, 0xf0, 0x94), (0xf0, 0xf7, 0xe6), (0x2b, 0x21, 0x14)
SAMPLES = 3
# The design is drawn on a field of 100 by 100, with y pointing down (docs/ontwerp/mompelaar-schets.html).
CUP_X, CUP_Y, CUP_SCALE, TURN = 42, 45, 2.3, radians(42)
PHONE_SCALE = 0.8   # phones cut a circle out of the icon


def bezier(a, b, c, d, steps=24):
    points = []
    for step in range(steps + 1):
        t = step / steps
        weights = ((1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t ** 3)
        points.append(tuple(sum(w * p[axis] for w, p in zip(weights, (a, b, c, d))) for axis in (0, 1)))
    return points


# The last curve ends far outside the icon, so the string always runs off the edge.
STRING = (bezier((61, 63), (74, 74), (70, 88), (82, 84)) + bezier((82, 84), (94, 80), (92, 72), (104, 80))[1:]
          + bezier((104, 80), (113, 86), (124, 88), (140, 82))[1:])


def on_string(x, y):
    if x < 58 or not 58 <= y <= 96:
        return False
    for (ax, ay), (bx, by) in zip(STRING, STRING[1:]):
        if ax - 2 <= x <= bx + 2 or bx - 2 <= x <= ax + 2:
            dx, dy = bx - ax, by - ay
            t = min(1, max(0, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
            if hypot(x - ax - t * dx, y - ay - t * dy) <= 2:
                return True
    return False


def colour(x, y):
    """The colour at one point of the 100 by 100 field."""
    dx, dy = (x - CUP_X) / CUP_SCALE, (y - CUP_Y) / CUP_SCALE
    u, v = dx * cos(TURN) + dy * sin(TURN), abs(dy * cos(TURN) - dx * sin(TURN))
    if ((u + 10) / 2.35) ** 2 + (v / 8.25) ** 2 <= 1:
        return INK
    if ((u + 10) / 3.85) ** 2 + (v / 9.75) ** 2 <= 1:
        return CREAM
    rounded = u <= 9 or v <= 4 or ((u - 9) / 2) ** 2 + ((v - 4) / 2.2) ** 2 <= 1
    if -10 <= u <= 11 and v <= 9 - (u + 10) * 2.8 / 19 and rounded:
        return CORAL
    return LIME if on_string(x, y) else FOREST


def pixel(size, px, py):
    total = [0, 0, 0]
    for sx in range(SAMPLES):
        for sy in range(SAMPLES):
            x, y = (px + (sx + 0.5) / SAMPLES) / size * 100, (py + (sy + 0.5) / SAMPLES) / size * 100
            for channel, value in enumerate(colour((x - 50) / PHONE_SCALE + 50, (y - 50) / PHONE_SCALE + 50)):
                total[channel] += value
    return bytes(round(value / SAMPLES ** 2) for value in total)


def write_png(size, colour_type, pixel_at):
    rows = b''.join(b'\x00' + b''.join(pixel_at(x, y) for x in range(size)) for y in range(size))
    chunk = lambda kind, data: (struct.pack('>I', len(data)) + kind + data
                                + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff))
    header = struct.pack('>IIBBBBB', size, size, 8, colour_type, 0, 0, 0)
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', header) + chunk(b'IDAT', zlib.compress(rows, 9)) + chunk(b'IEND', b'')


if __name__ == '__main__':
    for size in (192, 512):
        (ROOT / f'resources/telefoon/icoon-{size}.png').write_bytes(write_png(size, 2, lambda x, y: pixel(size, x, y)))
        print(f'icoon-{size}.png geschreven')
