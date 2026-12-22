# --- Module Summary ---
# What: Draw the Mac app icon (resources/AppIcon.icns) with the same cup on a string as the phone page.
# Connects to: telefoon_iconen.py (shapes and colours), resources/Info.plist and build.py (copies the result).
# Use: python3 -B scripts/app_icoon.py, only needed when the design changes.
# Phase: 16 — cup instead of microphone 2026-12-22 (phase 11 base 2026-12-22).
# Decisions: B25/B33; standard library plus the macOS tools sips and iconutil, rounded square on a 1024 px grid.
from pathlib import Path
import subprocess
import tempfile

from telefoon_iconen import RIM, ROOT, SAMPLES, colour, write_png

SIZE, BODY, CORNER, EDGE = 1024, 824, 185, 16
MARGIN = (SIZE - BODY) / 2


def depth(x, y):
    """How far a point lies inside the rounded square, in pixels; negative is outside."""
    dx = max(MARGIN + CORNER - x, x - (SIZE - MARGIN - CORNER))
    dy = max(MARGIN + CORNER - y, y - (SIZE - MARGIN - CORNER))
    if dx > 0 and dy > 0:
        return CORNER - (dx * dx + dy * dy) ** 0.5
    return CORNER - max(dx, dy)


def pixel(px, py):
    total, body = [0, 0, 0], 0
    for sx in range(SAMPLES):
        for sy in range(SAMPLES):
            x, y = px + (sx + 0.5) / SAMPLES, py + (sy + 0.5) / SAMPLES
            inside = depth(x, y)
            if inside < 0:
                continue
            body += 1
            here = RIM if inside < EDGE else colour((x - MARGIN) / BODY * 100, (y - MARGIN) / BODY * 100)
            for channel, value in enumerate(here):
                total[channel] += value
    if body == 0:
        return bytes(4)
    return bytes([round(value / body) for value in total] + [round(255 * body / SAMPLES ** 2)])


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as folder:
        source, icons = Path(folder) / 'icon.png', Path(folder) / 'AppIcon.iconset'
        source.write_bytes(write_png(SIZE, 6, pixel))
        icons.mkdir()
        for points in (16, 32, 128, 256, 512):
            for scale, suffix in ((1, ''), (2, '@2x')):
                target = icons / f'icon_{points}x{points}{suffix}.png'
                subprocess.run(['sips', '-z', str(points * scale), str(points * scale), str(source), '--out', str(target)],
                               check=True, capture_output=True)
        subprocess.run(['iconutil', '-c', 'icns', str(icons), '-o', str(ROOT / 'resources/AppIcon.icns')], check=True)
    print('resources/AppIcon.icns geschreven')
